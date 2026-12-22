"""
Modelo CNN para classificação de bolinhas de gabarito.

Entrada: patch 65×65 grayscale normalizado [0, 1].
Saída:   3 classes — VAZIA (0), MARCADA (1), INVALIDA (2).

Arquitetura mínima (~47k parâmetros, <1ms por patch em CPU).
"""

import torch
import torch.nn as nn


# Nomes das classes na ordem dos índices.
CLASSES = ["VAZIA", "MARCADA", "INVALIDA"]
TAMANHO_PATCH = 65


class BolinhaCNN(nn.Module):
    """CNN para classificar patches de bolinhas de gabarito."""

    def __init__(self, num_classes: int = 3):
        super().__init__()
        self.features = nn.Sequential(
            # Bloco 1: 65×65 → 32×32
            nn.Conv2d(1, 16, kernel_size=3, padding=1),
            nn.BatchNorm2d(16),
            nn.ReLU(inplace=True),
            nn.AvgPool2d(2),

            # Bloco 2: 32×32 → 15×15
            nn.Conv2d(16, 32, kernel_size=3, padding=1),
            nn.BatchNorm2d(32),
            nn.ReLU(inplace=True),
            nn.AvgPool2d(2),

            # Bloco 3: 15×15 → 7×7
            nn.Conv2d(32, 64, kernel_size=3, padding=1),
            nn.BatchNorm2d(64),
            nn.ReLU(inplace=True),
            nn.AvgPool2d(2),
        )

        self.classifier = nn.Sequential(
            nn.AdaptiveAvgPool2d(1),  # 64-d vector
            nn.Flatten(),
            nn.Linear(64, 64),
            nn.ReLU(inplace=True),
            nn.Dropout(0.3),
            nn.Linear(64, num_classes),
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        x = self.features(x)
        x = self.classifier(x)
        return x


def contar_parametros(modelo: nn.Module) -> int:
    return sum(p.numel() for p in modelo.parameters() if p.requires_grad)


if __name__ == "__main__":
    m = BolinhaCNN()
    print(f"Parâmetros: {contar_parametros(m):,}")
    print(m)

    # Teste com batch de 8 patches.
    x = torch.randn(8, 1, TAMANHO_PATCH, TAMANHO_PATCH)
    y = m(x)
    print(f"Entrada: {x.shape} → Saída: {y.shape}")
    print(f"Probs:   {torch.softmax(y[0], dim=0).tolist()}")
