// Página inicial — lista de lotes.
import { listarLotes, type LoteResumo } from "@/lib/api";
import { LotesTabela } from "./lotes-tabela";

export const dynamic = "force-dynamic";

export default async function PaginaInicial() {
  let lotes: LoteResumo[] = [];
  let erro: string | null = null;

  try {
    lotes = await listarLotes({ porPagina: 50, ordem: "recentes" });
  } catch (e) {
    erro = e instanceof Error ? e.message : "Erro ao carregar lotes";
  }

  return (
    <div className="container">
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          marginBottom: "var(--espaco-xl)",
        }}
      >
        <h1 style={{ fontSize: 24, fontWeight: 700 }}>Lotes</h1>
      </div>

      {erro ? (
        <div className="card vazio">
          <p>Não foi possível conectar ao servidor.</p>
          <p style={{ fontSize: 13 }}>{erro}</p>
        </div>
      ) : lotes.length === 0 ? (
        <div className="card vazio">
          <p>Nenhum lote encontrado.</p>
          <p style={{ fontSize: 13, color: "var(--cor-texto-fraco)" }}>
            Envie folhas pelo app mobile para começar.
          </p>
        </div>
      ) : (
        <LotesTabela lotes={lotes} />
      )}
    </div>
  );
}
