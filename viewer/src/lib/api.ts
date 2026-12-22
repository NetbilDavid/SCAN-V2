// Cliente de API para o servidor SCAN-V2.

const BASE = process.env.SERVIDOR_URL ?? "http://localhost:3101";

export function apiUrl(path: string): string {
  return `${BASE}${path}`;
}

export async function apiFetch<T>(path: string, init?: RequestInit): Promise<T> {
  const res = await fetch(apiUrl(path), {
    cache: "no-store",
    ...init,
  });
  if (!res.ok) {
    throw new Error(`API ${res.status}: ${await res.text()}`);
  }
  return res.json();
}

// ── Tipos ───────────────────────────────────────────────────────────────────

export interface LoteResumo {
  id: number;
  nome: string;
  criadoEm: string;
  total: number;
  lidas: number;
  ok: number;
  erros: number;
  processando: boolean;
}

export interface QuestaoInfo {
  numero: number;
  resposta: string | null;
  decisaoHumana: string | null;
  status: string;
  alternativas: Record<string, number>;
}

export interface FolhaInfo {
  numero: number;
  ok: boolean;
  motivo: string | null;
  questoes: QuestaoInfo[];
  materias: string[];
  atualizadoEm: string | null;
}

export interface LoteDetalhe {
  id: number;
  nome: string;
  criadoEm: string;
  total: number;
  processando: boolean;
  folhas: FolhaInfo[];
}

// ── Endpoints ───────────────────────────────────────────────────────────────

export function listarLotes(params?: {
  pagina?: number;
  porPagina?: number;
  ordem?: string;
  q?: string;
}): Promise<LoteResumo[]> {
  const sp = new URLSearchParams();
  if (params?.pagina) sp.set("pagina", String(params.pagina));
  if (params?.porPagina) sp.set("porPagina", String(params.porPagina));
  if (params?.ordem) sp.set("ordem", params.ordem);
  if (params?.q) sp.set("q", params.q);
  const qs = sp.toString();
  return apiFetch(`/lotes${qs ? `?${qs}` : ""}`);
}

export function buscarLote(id: number): Promise<LoteDetalhe> {
  return apiFetch(`/lotes/${id}`);
}

export function renomearLote(id: number, nome: string) {
  return apiFetch(`/lotes/${id}`, {
    method: "PATCH",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ nome }),
  });
}

export function apagarLote(id: number) {
  return apiFetch(`/lotes/${id}`, { method: "DELETE" });
}

export function reprocessarLote(id: number) {
  return apiFetch(`/lotes/${id}/reprocessar`, { method: "POST" });
}

export function reprocessarTodos() {
  return apiFetch(`/reprocessar-todos`, { method: "POST" });
}

export function apagarFolha(loteId: number, numero: number) {
  return apiFetch(`/lotes/${loteId}/folhas/${numero}`, { method: "DELETE" });
}

export function urlImagem(
  loteId: number,
  folhaNum: number,
  tipo: string,
  largura?: number
): string {
  const base = apiUrl(`/lotes/${loteId}/folhas/${folhaNum}/${tipo}`);
  return largura ? `${base}?largura=${largura}` : base;
}

export function urlPdf(loteId: number): string {
  return apiUrl(`/lotes/${loteId}/pdf`);
}

export function urlPdfFolha(loteId: number, folhaNum: number): string {
  return apiUrl(`/lotes/${loteId}/folhas/${folhaNum}/gabarito`);
}
