// Página de detalhe do lote — grade de folhas + painel de inspeção.
import { buscarLote } from "@/lib/api";
import { MesaDoLote } from "./mesa-do-lote";
import { notFound } from "next/navigation";

export const dynamic = "force-dynamic";

export default async function PaginaLote({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const loteId = Number(id);
  if (isNaN(loteId)) notFound();

  let lote;
  try {
    lote = await buscarLote(loteId);
  } catch {
    notFound();
  }

  return (
    <div className="container">
      <MesaDoLote loteInicial={lote} />
    </div>
  );
}
