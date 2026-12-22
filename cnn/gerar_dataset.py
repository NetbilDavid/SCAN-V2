"""
Gerador de dataset a partir de lotes processados pelo SCAN-V2.

Lê os lotes no diretório data/lotes/, extrai os patches de cada bolinha
usando as coordenadas salvas no lote.json (campo "bolinhas") e classifica
automaticamente com base nos resultados de alta confiança.

Uso:
    python gerar_dataset.py --lotes ../data/lotes --saida ./dataset

Estrutura esperada do lote.json (por questão):
    "bolinhas": {
        "A": {"cx": 312, "cy": 540, "raio": 15, "forca": -2.5, "miolo": 0.001, "formato": "preenchimento"},
        ...
    }

Critérios de auto-labeling (alta confiança):
  - VAZIA:    forca < -1.0 (claramente sem tinta)
  - MARCADA:  forca > 4.0 e formato == "preenchimento" (claramente marcada)
  - INVALIDA: tem tinta mas formato != "preenchimento" (cruz, risco, dupla)

Patches ambíguos (forca entre -1 e 4) são salvos em REVISAR/ para
classificação manual.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image


def extrair_patches(pasta_lotes: Path, pasta_saida: Path):
    """Extrai patches de bolinhas dos lotes processados."""

    for classe in ["VAZIA", "MARCADA", "INVALIDA", "REVISAR"]:
        (pasta_saida / classe).mkdir(parents=True, exist_ok=True)

    contadores = {"VAZIA": 0, "MARCADA": 0, "INVALIDA": 0, "REVISAR": 0}

    for lote_dir in sorted(pasta_lotes.iterdir()):
        if not lote_dir.is_dir():
            continue

        lote_json = lote_dir / "lote.json"
        if not lote_json.exists():
            continue

        lote = json.loads(lote_json.read_text(encoding="utf-8"))
        lote_id = lote.get("id", lote_dir.name)

        for folha in lote.get("folhas", []):
            if not folha.get("ok"):
                continue

            numero = folha.get("numero", 0)
            pasta_folha = lote_dir / f"folha_{str(numero).zfill(2)}"
            img_alinhada = pasta_folha / "alinhada.png"

            if not img_alinhada.exists():
                continue

            img = Image.open(img_alinhada).convert("L")
            img_arr = np.array(img)

            for questao in folha.get("questoes", []):
                bolinhas = questao.get("bolinhas", {})

                for alt_key, dados in bolinhas.items():
                    if not isinstance(dados, dict):
                        continue

                    cx = dados.get("cx")
                    cy = dados.get("cy")
                    if cx is None or cy is None:
                        continue

                    # Recortar patch 65×65.
                    metade = 32
                    y1 = max(0, int(cy) - metade)
                    y2 = min(img_arr.shape[0], int(cy) + metade + 1)
                    x1 = max(0, int(cx) - metade)
                    x2 = min(img_arr.shape[1], int(cx) + metade + 1)

                    patch = img_arr[y1:y2, x1:x2]
                    if patch.shape[0] != 65 or patch.shape[1] != 65:
                        continue

                    # Classificar pela força e formato.
                    forca = dados.get("forca", 0)
                    formato = dados.get("formato", "")
                    miolo = dados.get("miolo", 0)

                    if forca < -1.0:
                        classe = "VAZIA"
                    elif forca > 4.0 and formato == "preenchimento":
                        classe = "MARCADA"
                    elif forca > 2.5 and miolo > 0.075 and formato != "preenchimento":
                        classe = "INVALIDA"
                    else:
                        classe = "REVISAR"

                    contadores[classe] += 1
                    nome = f"l{lote_id}_f{numero}_q{questao.get('numero', 0)}_{alt_key}.png"
                    Image.fromarray(patch).save(pasta_saida / classe / nome)

    print("\nDataset gerado:")
    for classe, n in contadores.items():
        print(f"  {classe}: {n} patches")
    print(f"\nTotal: {sum(contadores.values())}")
    print(f"\nPatches em REVISAR/ precisam de classificação manual.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Gerar dataset de patches")
    parser.add_argument("--lotes", required=True, help="Pasta data/lotes/")
    parser.add_argument("--saida", default="./dataset", help="Pasta de saída")
    args = parser.parse_args()
    extrair_patches(Path(args.lotes), Path(args.saida))
