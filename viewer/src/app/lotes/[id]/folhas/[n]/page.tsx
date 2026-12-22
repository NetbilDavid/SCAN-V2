// Página de detalhe da folha — visualizador + respostas.
import { buscarLote } from "@/lib/api";
import { MesaDaFolha } from "./mesa-da-folha";
import { notFound } from "next/navigation";

export const dynamic = "force-dynamic";

export default async function PaginaFolha({
  params,
}: {
  params: Promise<{ id: string; n: string }>;
}) {
  const { id, n } = await params;
  const loteId = Number(id);
  const folhaNum = Number(n);
  if (isNaN(loteId) || isNaN(folhaNum)) notFound();

  let lote;
  try {
    lote = await buscarLote(loteId);
  } catch {
    notFound();
  }

  const folha = lote.folhas.find((f) => f.numero === folhaNum);
  if (!folha) notFound();

  const totalFolhas = lote.folhas.length;
  return (
    <div className="container">
      <MesaDaFolha
        loteId={loteId}
        loteNome={lote.nome}
        folha={folha}
        totalFolhas={totalFolhas}
      />
    </div>
  );
}
