"""
Script de treinamento da CNN de bolinhas.

Uso:
    python treinar.py --dataset ./dataset --epochs 30 --batch 32

O dataset deve ter a estrutura:
    dataset/
        VAZIA/
            patch_001.png
            patch_002.png
        MARCADA/
            patch_001.png
        INVALIDA/
            patch_001.png

Saída: modelo treinado em `modelo_bolinha.pth` e exportado para `modelo_bolinha.onnx`.
"""

import argparse
import os
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader, Dataset, random_split
from torchvision import transforms
from PIL import Image
from sklearn.metrics import classification_report, confusion_matrix

from modelo import BolinhaCNN, CLASSES, TAMANHO_PATCH
from exportar import exportar_onnx


class DatasetBolinhas(Dataset):
    """Carrega patches de bolinhas organizados por pasta/classe."""

    def __init__(self, raiz: str, transform=None):
        self.amostras: list[tuple[str, int]] = []
        self.transform = transform

        for idx, classe in enumerate(CLASSES):
            pasta = Path(raiz) / classe
            if not pasta.exists():
                print(f"  [aviso] pasta não encontrada: {pasta}")
                continue
            for arq in sorted(pasta.iterdir()):
                if arq.suffix.lower() in (".png", ".jpg", ".jpeg", ".bmp"):
                    self.amostras.append((str(arq), idx))

        print(f"  Total de amostras: {len(self.amostras)}")
        for idx, classe in enumerate(CLASSES):
            n = sum(1 for _, c in self.amostras if c == idx)
            print(f"    {classe}: {n}")

    def __len__(self):
        return len(self.amostras)

    def __getitem__(self, i):
        caminho, classe = self.amostras[i]
        img = Image.open(caminho).convert("L")  # grayscale
        img = img.resize((TAMANHO_PATCH, TAMANHO_PATCH), Image.BILINEAR)
        if self.transform:
            img = self.transform(img)
        else:
            arr = np.array(img, dtype=np.float32) / 255.0
            img = torch.from_numpy(arr).unsqueeze(0)
        return img, classe


def treinar(args):
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Dispositivo: {device}")

    # Transforms com data augmentation para treino.
    transform_treino = transforms.Compose([
        transforms.RandomRotation(5),
        transforms.RandomAffine(0, translate=(0.05, 0.05)),
        transforms.RandomResizedCrop(TAMANHO_PATCH, scale=(0.9, 1.1)),
        transforms.ToTensor(),  # [0, 1], shape (1, H, W)
    ])
    transform_val = transforms.Compose([
        transforms.Resize((TAMANHO_PATCH, TAMANHO_PATCH)),
        transforms.ToTensor(),
    ])

    # Dataset.
    print(f"\nCarregando dataset de: {args.dataset}")
    dataset_full = DatasetBolinhas(args.dataset, transform=transform_treino)
    if len(dataset_full) == 0:
        print("Dataset vazio! Crie as pastas VAZIA/, MARCADA/, INVALIDA/ com imagens.")
        return

    # Split 80/20.
    n_val = max(1, int(len(dataset_full) * 0.2))
    n_treino = len(dataset_full) - n_val
    ds_treino, ds_val = random_split(dataset_full, [n_treino, n_val])

    # Substituir transform na validação.
    ds_val.dataset = DatasetBolinhas(args.dataset, transform=transform_val)

    loader_treino = DataLoader(ds_treino, batch_size=args.batch, shuffle=True,
                               num_workers=0, pin_memory=True)
    loader_val = DataLoader(ds_val, batch_size=args.batch, shuffle=False,
                            num_workers=0)

    print(f"Treino: {n_treino} | Validação: {n_val}")

    # Modelo.
    modelo = BolinhaCNN().to(device)
    criterio = nn.CrossEntropyLoss()
    otimizador = torch.optim.AdamW(modelo.parameters(), lr=args.lr,
                                    weight_decay=1e-4)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(
        otimizador, T_max=args.epochs)

    melhor_acc = 0.0
    caminho_melhor = Path(args.output) / "modelo_bolinha.pth"
    caminho_melhor.parent.mkdir(parents=True, exist_ok=True)

    # Loop de treino.
    for epoch in range(1, args.epochs + 1):
        modelo.train()
        total_loss = 0.0
        corretos = 0
        total = 0

        for imgs, labels in loader_treino:
            imgs, labels = imgs.to(device), labels.to(device)
            otimizador.zero_grad()
            saida = modelo(imgs)
            loss = criterio(saida, labels)
            loss.backward()
            otimizador.step()

            total_loss += loss.item() * imgs.size(0)
            corretos += (saida.argmax(1) == labels).sum().item()
            total += imgs.size(0)

        scheduler.step()
        acc_treino = corretos / total if total > 0 else 0

        # Validação.
        modelo.eval()
        val_corretos = 0
        val_total = 0
        y_true, y_pred = [], []

        with torch.no_grad():
            for imgs, labels in loader_val:
                imgs, labels = imgs.to(device), labels.to(device)
                saida = modelo(imgs)
                preds = saida.argmax(1)
                val_corretos += (preds == labels).sum().item()
                val_total += imgs.size(0)
                y_true.extend(labels.cpu().tolist())
                y_pred.extend(preds.cpu().tolist())

        acc_val = val_corretos / val_total if val_total > 0 else 0
        lr = otimizador.param_groups[0]["lr"]

        print(f"Epoch {epoch:3d}/{args.epochs} | "
              f"Loss: {total_loss / total:.4f} | "
              f"Acc treino: {acc_treino:.3f} | "
              f"Acc val: {acc_val:.3f} | "
              f"LR: {lr:.6f}")

        if acc_val > melhor_acc:
            melhor_acc = acc_val
            torch.save(modelo.state_dict(), caminho_melhor)
            print(f"  → Melhor modelo salvo ({acc_val:.3f})")

    # Relatório final.
    print(f"\n{'='*60}")
    print(f"Melhor acurácia de validação: {melhor_acc:.3f}")
    print(f"\nRelatório de classificação:")
    print(classification_report(y_true, y_pred, target_names=CLASSES))
    print("Matriz de confusão:")
    print(confusion_matrix(y_true, y_pred))

    # Exportar ONNX.
    caminho_onnx = Path(args.output) / "modelo_bolinha.onnx"
    modelo.load_state_dict(torch.load(caminho_melhor, weights_only=True))
    exportar_onnx(modelo, str(caminho_onnx))
    print(f"\nModelo ONNX exportado: {caminho_onnx}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Treinar CNN de bolinhas")
    parser.add_argument("--dataset", required=True, help="Pasta com dataset")
    parser.add_argument("--epochs", type=int, default=30)
    parser.add_argument("--batch", type=int, default=32)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--output", default=".", help="Pasta de saída")
    args = parser.parse_args()
    treinar(args)
