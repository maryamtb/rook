import Image from "next/image";
import Link from "next/link";
import type { ReactNode } from "react";

export function PageHeader() {
  return (
    <Link href="/" className="inline-flex items-center gap-3 font-mono text-lg font-semibold tracking-tight">
      <Image src="/icon-128.png" alt="" width={40} height={40} className="rounded-[9px]" />
      Rook
    </Link>
  );
}

export function PolicyLinks() {
  return (
    <>
      <Link href="/pricing">Pricing</Link>
      <Link href="/privacy">Privacy</Link>
      <Link href="/terms">Terms</Link>
      <Link href="/refunds">Refunds</Link>
    </>
  );
}

export function PageFooter() {
  return (
    <footer className="mt-16 flex flex-wrap justify-between gap-5 border-t border-border/50 pt-6 text-[13px] text-muted-foreground [&_a:hover]:text-foreground">
      <nav aria-label="Pricing and policies" className="flex flex-wrap gap-x-5 gap-y-3">
        <PolicyLinks />
      </nav>
      <a href="mailto:hello@userook.app">hello@userook.app</a>
    </footer>
  );
}

export function LegalPage({ title, children }: { title: string; children: ReactNode }) {
  return (
    <main className="mx-auto min-h-screen max-w-[728px] px-6 py-12 md:py-20">
      <PageHeader />
      <header className="my-12">
        <h1 className="font-mono text-4xl font-bold tracking-tight">{title}</h1>
        <p className="mt-3 text-sm text-muted-foreground">Updated December 25, 2026</p>
      </header>
      <div className="space-y-10 text-[15px] leading-[1.75] text-foreground/85 [&_a]:underline [&_a]:decoration-muted-foreground [&_a]:underline-offset-4 [&_a:hover]:text-foreground">
        {children}
      </div>
      <PageFooter />
    </main>
  );
}

export function LegalSection({ title, children }: { title?: string; children: ReactNode }) {
  return (
    <section className="space-y-3">
      {title && <h2 className="text-lg font-semibold tracking-tight text-foreground">{title}</h2>}
      {children}
    </section>
  );
}
