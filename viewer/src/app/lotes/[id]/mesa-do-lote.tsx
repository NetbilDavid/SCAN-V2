"use client";

import {
  type LoteDetalhe,
  type FolhaInfo,
  urlImagem,
  urlPdf,
  buscarLote as fetchLote,
  reprocessarLote,
  apagarFolha,
} from "@/lib/api";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState } from "react";

export function MesaDoLote({ loteInicial }: { loteInicial: LoteDetalhe }) {
  const router = useRouter();
  const [lote, setLote] = useState(loteInicial);
  const [selecionada, setSelecionada] = useState<FolhaInfo | null>(null);
  const [abaImagem, setAbaImagem] = useState<"leitura" | "crua">("leitura");
  const pollingRef = useRef<ReturnType<typeof setInterval> | null>(null);

  const lidas = lote.folhas.filter((f) => f.atualizadoEm != null).length;
  const ok = lote.folhas.filter((f) => f.ok).length;
  const erros = lidas - ok;

  // Polling enquanto processando.
  const atualizar = useCallback(async () => {
    try {
      const novo = await fetchLote(lote.id);
      setLote(novo);
      if (!novo.processando && pollingRef.current != null) {
        clearInterval(pollingRef.current);
        pollingRef.current = null;
      }
    } catch {}
  }, [lote.id]);

  useEffect(() => {
    if (lote.processando) {
      pollingRef.current = setInterval(atualizar, 2000);
    }
    return () => {
      if (pollingRef.current != null) clearInterval(pollingRef.current);
    };
  }, [lote.processando, atualizar]);

  async function reprocessar() {
    try {
      const novo = await reprocessarLote(lote.id) as LoteDetalhe;
      setLote(novo);
    } catch {}
  }

  async function removerFolha(folha: FolhaInfo) {
    if (!confirm(`Remover folha ${folha.numero}?`)) return;
    try {
      await apagarFolha(lote.id, folha.numero);
      setSelecionada(null);
      await atualizar();
    } catch {}
  }

  return (
    <>
      {/* Cabeçalho do lote. */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          gap: "var(--espaco-lg)",
          marginBottom: "var(--espaco-xl)",
        }}
      >
        <button className="btn btn--fantasma" onClick={() => router.push("/")}>
          ← Voltar
        </button>
        <h1 style={{ fontSize: 20, fontWeight: 700, flex: 1 }}>{lote.nome}</h1>
        <div style={{ display: "flex", gap: "var(--espaco-md)" }}>
          <Stat label="Total" valor={lote.total} />
          <Stat label="Lidas" valor={lidas} cor="var(--cor-info)" />
          <Stat label="OK" valor={ok} cor="var(--cor-ok)" />
          <Stat label="Erros" valor={erros} cor="var(--cor-erro)" />
        </div>
        <div style={{ display: "flex", gap: "var(--espaco-sm)" }}>
          {!lote.processando && (
            <button className="btn btn--fantasma" onClick={reprocessar}>
              Reprocessar
            </button>
          )}
          {lidas > 0 && (
            <a
              href={urlPdf(lote.id)}
              target="_blank"
              rel="noreferrer"
              className="btn btn--primario"
            >
              PDF
            </a>
          )}
        </div>
      </div>

      {/* Progresso. */}
      {lote.processando && (
        <div className="progresso" style={{ marginBottom: "var(--espaco-lg)" }}>
          <span style={{ fontSize: 13, color: "var(--cor-alerta)" }}>
            Processando {lidas}/{lote.total}
          </span>
          <div className="progresso__barra">
            <div
              className="progresso__fill"
              style={{
                width: lote.total > 0 ? `${(lidas / lote.total) * 100}%` : "0%",
              }}
            />
          </div>
        </div>
      )}

      {/* Layout split. */}
      <div className="split">
        {/* Grade de miniaturas. */}
        <div>
          {lote.folhas.length === 0 ? (
            <div className="card vazio">Nenhuma folha processada.</div>
          ) : (
            <div className="grade">
              {lote.folhas.map((folha) => {
                const lida = folha.atualizadoEm != null;
                return (
                  <div
                    key={folha.numero}
                    className={`grade__item card ${
                      selecionada?.numero === folha.numero
                        ? "grade__item--selecionado"
                        : ""
                    }`}
                    onClick={() => setSelecionada(folha)}
                  >
                    {lida ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={urlImagem(lote.id, folha.numero, "leitura", 240)}
                        alt={`Folha ${folha.numero}`}
                        loading="lazy"
                      />
                    ) : (
                      <div
                        className="vazio"
                        style={{ height: "100%", fontSize: 12 }}
                      >
                        Aguardando
                      </div>
                    )}
                    <span className="grade__numero">{folha.numero}</span>
                    {lida && (
                      <div className="grade__badge">
                        <span
                          className={`badge ${
                            folha.ok ? "badge--ok" : "badge--erro"
                          }`}
                        >
                          {folha.ok ? "OK" : "Erro"}
                        </span>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          )}
        </div>

        {/* Painel de inspeção. */}
        <div className="painel">
          {selecionada ? (
            <div className="card" style={{ overflow: "hidden" }}>
              {/* Imagem. */}
              <div className="visualizador">
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img
                  src={urlImagem(lote.id, selecionada.numero, abaImagem, 600)}
                  alt={`Folha ${selecionada.numero}`}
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

              {/* Info. */}
              <div style={{ padding: "var(--espaco-lg)" }}>
                <div
                  style={{
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "space-between",
                    marginBottom: "var(--espaco-md)",
                  }}
                >
                  <h3 style={{ fontSize: 16, fontWeight: 600 }}>
                    Folha {selecionada.numero}
                  </h3>
                  <span
                    className={`badge ${
                      selecionada.ok ? "badge--ok" : "badge--erro"
                    }`}
                  >
                    {selecionada.ok
                      ? "OK"
                      : selecionada.motivo ?? "Erro"}
                  </span>
                </div>

                <p
                  style={{
                    fontSize: 13,
                    color: "var(--cor-texto-fraco)",
                    marginBottom: "var(--espaco-md)",
                  }}
                >
                  {selecionada.questoes.length} questões •{" "}
                  {selecionada.questoes.filter((q) => (q.decisaoHumana ?? q.resposta ?? "").length > 0).length}{" "}
                  respondidas
                </p>

                {/* Fichas de resposta resumo. */}
                <div className="fichas">
                  {selecionada.questoes.map((q) => {
                    const resp = q.decisaoHumana ?? q.resposta ?? "";
                    let classe = "ficha--branca";
                    if (q.decisaoHumana) classe = "ficha--humana";
                    else if (q.status.includes("INVÁLIDA") || q.status.includes("INVALIDA"))
                      classe = "ficha--invalida";
                    else if (resp) classe = "ficha--marcada";
                    return (
                      <div key={q.numero} className={`ficha ${classe}`}>
                        {resp || "—"}
                      </div>
                    );
                  })}
                </div>

                {/* Ações. */}
                <div
                  style={{
                    display: "flex",
                    gap: "var(--espaco-sm)",
                    marginTop: "var(--espaco-lg)",
                  }}
                >
                  <a
                    href={`/lotes/${lote.id}/folhas/${selecionada.numero}`}
                    className="btn btn--primario"
                    style={{ flex: 1, justifyContent: "center" }}
                  >
                    Abrir detalhes
                  </a>
                  <button
                    className="btn btn--perigo"
                    onClick={() => removerFolha(selecionada)}
                  >
                    Remover
                  </button>
                </div>
              </div>
            </div>
          ) : (
            <div className="card vazio" style={{ minHeight: 300 }}>
              <p>Selecione uma folha para inspecionar.</p>
            </div>
          )}
        </div>
      </div>
    </>
  );
}

function Stat({
  label,
  valor,
  cor,
}: {
  label: string;
  valor: number;
  cor?: string;
}) {
  return (
    <div style={{ textAlign: "center" }}>
      <div
        style={{
          fontFamily: "var(--fonte-mono)",
          fontSize: 18,
          fontWeight: 700,
          color: cor,
        }}
      >
        {valor}
      </div>
      <div style={{ fontSize: 11, color: "var(--cor-texto-fraco)" }}>
        {label}
      </div>
    </div>
  );
}
