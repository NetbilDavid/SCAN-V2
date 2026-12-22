"use client";

import { type LoteResumo, urlPdf, apiUrl } from "@/lib/api";
import { useRouter } from "next/navigation";
import { useState } from "react";

function situacao(lote: LoteResumo) {
  if (lote.processando)
    return { label: "Em andamento", classe: "badge--alerta" };
  if (lote.lidas < lote.total)
    return { label: "Pendente", classe: "badge--alerta" };
  if (lote.erros > 0) return { label: "Com erros", classe: "badge--erro" };
  return { label: "Concluído", classe: "badge--ok" };
}

export function LotesTabela({ lotes }: { lotes: LoteResumo[] }) {
  const router = useRouter();
  const [busca, setBusca] = useState("");

  const filtrados = busca
    ? lotes.filter((l) =>
        l.nome.toLowerCase().includes(busca.toLowerCase())
      )
    : lotes;

  async function reprocessarTodos() {
    if (!confirm("Reprocessar todos os lotes?")) return;
    await fetch(apiUrl("/reprocessar-todos"), { method: "POST" });
    router.refresh();
  }

  return (
    <>
      <div
        style={{
          display: "flex",
          gap: "var(--espaco-md)",
          marginBottom: "var(--espaco-lg)",
        }}
      >
        <input
          type="text"
          placeholder="Buscar lote..."
          value={busca}
          onChange={(e) => setBusca(e.target.value)}
          style={{
            flex: 1,
            padding: "var(--espaco-sm) var(--espaco-md)",
            border: "1px solid var(--cor-borda)",
            borderRadius: "var(--raio-md)",
            fontSize: 14,
          }}
        />
        <button className="btn btn--fantasma" onClick={reprocessarTodos}>
          Reprocessar todos
        </button>
      </div>

      <div className="card">
        <table className="tabela">
          <thead>
            <tr>
              <th>ID</th>
              <th>Nome</th>
              <th>Folhas</th>
              <th>Lidas</th>
              <th>OK</th>
              <th>Erros</th>
              <th>Situação</th>
              <th>Ações</th>
            </tr>
          </thead>
          <tbody>
            {filtrados.map((lote) => {
              const sit = situacao(lote);
              return (
                <tr
                  key={lote.id}
                  style={{ cursor: "pointer" }}
                  onClick={() => router.push(`/lotes/${lote.id}`)}
                >
                  <td style={{ fontFamily: "var(--fonte-mono)", fontSize: 13 }}>
                    {lote.id}
                  </td>
                  <td style={{ fontWeight: 500 }}>{lote.nome}</td>
                  <td>{lote.total}</td>
                  <td>{lote.lidas}</td>
                  <td style={{ color: "var(--cor-ok)" }}>{lote.ok}</td>
                  <td style={{ color: lote.erros > 0 ? "var(--cor-erro)" : "inherit" }}>
                    {lote.erros}
                  </td>
                  <td>
                    <span className={`badge ${sit.classe}`}>{sit.label}</span>
                  </td>
                  <td>
                    <a
                      href={urlPdf(lote.id)}
                      target="_blank"
                      rel="noreferrer"
                      onClick={(e) => e.stopPropagation()}
                      className="btn btn--fantasma"
                      style={{ fontSize: 12, padding: "2px 8px" }}
                    >
                      PDF
                    </a>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </>
  );
}
