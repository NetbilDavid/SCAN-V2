"use client";

import {
  type FolhaInfo,
  type QuestaoInfo,
  urlImagem,
  urlPdfFolha,
} from "@/lib/api";
import { useRouter } from "next/navigation";
import { useState } from "react";

interface Props {
  loteId: number;
  loteNome: string;
  folha: FolhaInfo;
  totalFolhas: number;
}

type FiltroResp = "todas" | "marcadas" | "brancas" | "invalidas";

export function MesaDaFolha({ loteId, loteNome, folha, totalFolhas }: Props) {
  const router = useRouter();
  const [abaImagem, setAbaImagem] = useState<"leitura" | "crua">("leitura");
  const [filtro, setFiltro] = useState<FiltroResp>("todas");
  const [hover, setHover] = useState<QuestaoInfo | null>(null);

  function navFolha(delta: number) {
    const novo = folha.numero + delta;
    if (novo < 1 || novo > totalFolhas) return;
    router.push(`/lotes/${loteId}/folhas/${novo}`);
  }

  const questoesFiltradas = folha.questoes.filter((q) => {
    const resp = q.decisaoHumana ?? q.resposta ?? "";
    if (filtro === "marcadas") return resp.length > 0;
    if (filtro === "brancas") return resp.length === 0;
    if (filtro === "invalidas")
      return q.status.includes("INVÁLIDA") || q.status.includes("INVALIDA");
    return true;
  });

  return (
    <>
      {/* Cabeçalho. */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          gap: "var(--espaco-lg)",
          marginBottom: "var(--espaco-xl)",
        }}
      >
        <button
          className="btn btn--fantasma"
          onClick={() => router.push(`/lotes/${loteId}`)}
        >
          ← {loteNome}
        </button>
        <h1 style={{ fontSize: 20, fontWeight: 700, flex: 1 }}>
          Folha {folha.numero}
        </h1>
        <div style={{ display: "flex", gap: "var(--espaco-sm)" }}>
          <button
            className="btn btn--fantasma"
            onClick={() => navFolha(-1)}
            disabled={folha.numero <= 1}
          >
            ← Anterior
          </button>
          <button
            className="btn btn--fantasma"
            onClick={() => navFolha(1)}
            disabled={folha.numero >= totalFolhas}
          >
            Próxima →
          </button>
          <a
            href={urlPdfFolha(loteId, folha.numero)}
            target="_blank"
            rel="noreferrer"
            className="btn btn--primario"
          >
            PDF
          </a>
        </div>
      </div>

      {/* Status. */}
      <div
        style={{
          background: folha.ok ? "var(--cor-ok-leve)" : "var(--cor-erro-leve)",
          borderRadius: "var(--raio-md)",
          padding: "var(--espaco-md) var(--espaco-lg)",
          marginBottom: "var(--espaco-lg)",
          display: "flex",
          alignItems: "center",
          gap: "var(--espaco-md)",
        }}
      >
        <span
          className={`badge ${folha.ok ? "badge--ok" : "badge--erro"}`}
        >
          {folha.ok ? "Lida" : "Erro"}
        </span>
        <span style={{ fontSize: 14, color: "var(--cor-texto-fraco)" }}>
          {folha.ok
            ? `${folha.questoes.length} questões detectadas`
            : folha.motivo ?? "Erro na leitura"}
        </span>
        {folha.materias.length > 0 && (
          <span style={{ marginLeft: "auto", fontSize: 13 }}>
            {folha.materias.join(", ")}
          </span>
        )}
      </div>

      {/* Layout split. */}
      <div className="split">
        {/* Visualizador da imagem. */}
        <div>
          <div className="visualizador card">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={urlImagem(loteId, folha.numero, abaImagem)}
              alt={`Folha ${folha.numero} — ${abaImagem}`}
              style={{ width: "100%" }}
            />
            <div className="visualizador__abas">
              {(["leitura", "crua"] as const).map((aba) => (
                <button
                  key={aba}
                  className={`visualizador__aba ${
                    abaImagem === aba ? "visualizador__aba--ativa" : ""
                  }`}
                  onClick={() => setAbaImagem(aba)}
                >
                  {aba === "leitura" ? "Leitura" : "Original"}
                </button>
              ))}
            </div>
          </div>
        </div>

        {/* Respostas. */}
        <div className="painel">
          <div className="card" style={{ padding: "var(--espaco-lg)" }}>
            <div
              style={{
                display: "flex",
                alignItems: "center",
                justifyContent: "space-between",
                marginBottom: "var(--espaco-lg)",
              }}
            >
              <h2 style={{ fontSize: 16, fontWeight: 600 }}>Respostas</h2>
              <select
                value={filtro}
                onChange={(e) => setFiltro(e.target.value as FiltroResp)}
                style={{
                  padding: "4px 8px",
                  border: "1px solid var(--cor-borda)",
                  borderRadius: "var(--raio-sm)",
                  fontSize: 12,
                }}
              >
                <option value="todas">Todas</option>
                <option value="marcadas">Marcadas</option>
                <option value="brancas">Em branco</option>
                <option value="invalidas">Inválidas</option>
              </select>
            </div>

            <div className="fichas">
              {questoesFiltradas.map((q) => {
                const resp = q.decisaoHumana ?? q.resposta ?? "";
                let classe = "ficha--branca";
                if (q.decisaoHumana) classe = "ficha--humana";
                else if (
                  q.status.includes("INVÁLIDA") ||
                  q.status.includes("INVALIDA")
                )
                  classe = "ficha--invalida";
                else if (resp) classe = "ficha--marcada";
                return (
                  <div
                    key={q.numero}
                    className={`ficha ${classe}`}
                    onMouseEnter={() => setHover(q)}
                    onMouseLeave={() => setHover(null)}
                    title={`Q${q.numero}: ${resp || "—"}`}
                  >
                    {resp || "—"}
                  </div>
                );
              })}
            </div>

            {/* Tooltip da questão em hover. */}
            {hover && (
              <div
                style={{
                  marginTop: "var(--espaco-lg)",
                  padding: "var(--espaco-md)",
                  background: "var(--cor-fundo)",
                  borderRadius: "var(--raio-md)",
                  fontSize: 13,
                }}
              >
                <div style={{ fontWeight: 600, marginBottom: "var(--espaco-sm)" }}>
                  Questão {hover.numero}
                </div>
                {Object.entries(hover.alternativas)
                  .sort(([a], [b]) => a.localeCompare(b))
                  .map(([letra, valor]) => {
                    const resp = hover.decisaoHumana ?? hover.resposta ?? "";
                    const ativa = letra === resp;
                    return (
                      <div
                        key={letra}
                        style={{
                          display: "flex",
                          alignItems: "center",
                          gap: "var(--espaco-sm)",
                          marginBottom: 2,
                        }}
                      >
                        <span
                          style={{
                            width: 16,
                            fontWeight: ativa ? 700 : 400,
                            color: ativa ? "var(--cor-primaria)" : "inherit",
                          }}
                        >
                          {letra}
                        </span>
                        <div
                          style={{
                            flex: 1,
                            height: 8,
                            background: "var(--cor-borda)",
                            borderRadius: 4,
                            overflow: "hidden",
                          }}
                        >
                          <div
                            style={{
                              height: "100%",
                              width: `${Math.round(valor * 100)}%`,
                              background: ativa
                                ? "var(--cor-primaria)"
                                : "var(--cor-texto-fraco)",
                              borderRadius: 4,
                            }}
                          />
                        </div>
                        <span
                          style={{
                            fontFamily: "var(--fonte-mono)",
                            fontSize: 11,
                            width: 36,
                            textAlign: "right",
                          }}
                        >
                          {Math.round(valor * 100)}%
                        </span>
                      </div>
                    );
                  })}
                {hover.decisaoHumana && (
                  <div
                    style={{
                      marginTop: "var(--espaco-sm)",
                      fontSize: 11,
                      color: "var(--cor-info)",
                    }}
                  >
                    Decisão manual: {hover.decisaoHumana}
                  </div>
                )}
              </div>
            )}

            {/* Resumo. */}
            <div
              style={{
                marginTop: "var(--espaco-lg)",
                paddingTop: "var(--espaco-lg)",
                borderTop: "1px solid var(--cor-borda)",
                display: "flex",
                justifyContent: "space-between",
                fontSize: 13,
                color: "var(--cor-texto-fraco)",
              }}
            >
              <span>
                Marcadas:{" "}
                {
                  folha.questoes.filter(
                    (q) => (q.decisaoHumana ?? q.resposta ?? "").length > 0
                  ).length
                }
              </span>
              <span>
                Em branco:{" "}
                {
                  folha.questoes.filter(
                    (q) => (q.decisaoHumana ?? q.resposta ?? "").length === 0
                  ).length
                }
              </span>
              <span>
                Inválidas:{" "}
                {
                  folha.questoes.filter(
                    (q) =>
                      q.status.includes("INVÁLIDA") ||
                      q.status.includes("INVALIDA")
                  ).length
                }
              </span>
            </div>
          </div>
        </div>
      </div>
    </>
  );
}
