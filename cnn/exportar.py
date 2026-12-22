"""
Exporta o modelo treinado para ONNX.

Uso:
    python exportar.py --pth modelo_bolinha.pth --onnx modelo_bolinha.onnx
"""

import argparse

import torch
import onnx
import onnxruntime as ort
import numpy as np

from modelo import BolinhaCNN, TAMANHO_PATCH, CLASSES


def exportar_onnx(modelo: BolinhaCNN, caminho_onnx: str):
    """Exporta modelo PyTorch para ONNX com validação."""
    modelo.eval()
    dummy = torch.randn(1, 1, TAMANHO_PATCH, TAMANHO_PATCH)

    torch.onnx.export(
        modelo,
        dummy,
        caminho_onnx,
        input_names=["patch"],
        output_names=["logits"],
        dynamic_axes={
            "patch": {0: "batch"},
            "logits": {0: "batch"},
        },
        opset_version=17,
    )

    # Validar ONNX.
    onnx_model = onnx.load(caminho_onnx)
    onnx.checker.check_model(onnx_model)

    # Validar inferência.
    sess = ort.InferenceSession(caminho_onnx)
    entrada = np.random.randn(1, 1, TAMANHO_PATCH, TAMANHO_PATCH).astype(np.float32)
    saida_onnx = sess.run(None, {"patch": entrada})[0]

    with torch.no_grad():
        saida_torch = modelo(torch.from_numpy(entrada)).numpy()

    diff = np.abs(saida_onnx - saida_torch).max()
    print(f"ONNX exportado: {caminho_onnx}")
    print(f"  Validação: diferença máxima torch↔onnx = {diff:.6f}")
    if diff > 1e-4:
        print("  [AVISO] Diferença acima do esperado!")
    else:
        print("  [OK] Modelo ONNX validado com sucesso.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--pth", required=True, help="Caminho do .pth")
    parser.add_argument("--onnx", default="modelo_bolinha.onnx")
    args = parser.parse_args()

    modelo = BolinhaCNN()
    modelo.load_state_dict(torch.load(args.pth, weights_only=True))
    exportar_onnx(modelo, args.onnx)
