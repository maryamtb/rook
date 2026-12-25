import type { Metadata } from "next";
import Link from "next/link";
import { Check, Download } from "lucide-react";
import { PageFooter, PageHeader } from "@/components/legal-page";
import { DMG_URL } from "@/lib/constants";

export const metadata: Metadata = {
  title: "Pricing · Rook",
  description: "Get Rook for Mac free. Rook Pro is coming soon for a one-time payment of $29.99 USD.",
  alternates: { canonical: "/pricing" },
};

const plans = [
  {
    name: "Rook",
    price: "Free",
    term: "No account required",
    features: [
      "Unlimited notes in nested notebooks and collections",
      "Markdown import and export",
      "Code blocks with syntax highlighting",
      "A separate inbox for each connected AI tool",
      "Five themes",
    ],
  },
  {
    name: "Rook Pro",
    price: "$29.99",
    term: "One-time purchase",
    features: [
      "Everything in Rook, plus full note history and all 17 themes",
      "Optional iCloud sync across your Macs",
      "AI search and chat across notes and collections",
      "Listen to full notes, summaries or step-by-step explanations",
      "Summaries of public GitHub pull requests",
    ],
  },
];

export default function PricingPage() {
  return (
    <main className="mx-auto min-h-screen max-w-[920px] px-6 py-12 md:py-20">
      <PageHeader />
      <h1 className="mt-12 font-mono text-4xl font-bold tracking-tight">Pricing</h1>
      <p className="mt-4 leading-relaxed text-muted-foreground">
        Rook is a Markdown notebook for Mac. Keep your notes, code and answers from AI tools together.
      </p>
      <div className="mt-12 grid gap-12 md:grid-cols-2 md:gap-16">
        {plans.map(plan => {
          const pro = plan.name === "Rook Pro";
          return (
            <section key={plan.name} className={`flex flex-col border-t pt-6 ${pro ? "border-rook" : "border-border"}`}>
              <div className="flex items-center gap-3">
                <h2 className="text-xl font-semibold">{plan.name}</h2>
                {pro && <span className="rounded-full bg-rook/10 px-3 py-1 text-xs font-medium text-rook">Coming soon</span>}
              </div>
              <p className="mt-5 font-mono text-4xl font-bold tracking-tight">
                {plan.price}{pro && <span className="ml-2 text-base font-medium text-muted-foreground">USD</span>}
              </p>
              <p className="mt-2 text-sm text-muted-foreground">{plan.term}</p>
              <ul className="my-7 flex-1 space-y-3.5 text-[15px] leading-relaxed text-foreground/85">
                {plan.features.map(feature => (
                  <li key={feature} className="flex gap-3">
                    <Check aria-hidden className="mt-1 size-4 shrink-0 text-rook" />
                    {feature}
                  </li>
                ))}
              </ul>
              {pro ? (
                <p className="text-sm leading-relaxed text-muted-foreground">
                  At launch, we’ll email your license key after checkout.
                  Website purchases include a <Link href="/refunds" className="underline underline-offset-4 hover:text-foreground">14-day refund window</Link>.
                </p>
              ) : (
                <a className="inline-flex items-center gap-2 self-start rounded-lg bg-rook px-5 py-3 text-sm font-semibold text-black hover:bg-rook-hover" href={DMG_URL} download>
                  <Download aria-hidden className="size-4" /> Download Rook for Mac
                </a>
              )}
            </section>
          );
        })}
      </div>
      <PageFooter />
    </main>
  );
}
