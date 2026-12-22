import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "NetbilScan Viewer",
  description: "Painel de visualização de gabaritos — SCAN-V2",
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="pt-BR">
      <body>
        <header className="header">
          <div className="container header__inner">
            <a href="/" className="header__logo">
              NetbilScan
            </a>
            <nav className="header__nav">
              <a href="/">Lotes</a>
            </nav>
          </div>
        </header>
        <main style={{ padding: "var(--espaco-xl) 0" }}>{children}</main>
      </body>
    </html>
  );
}
