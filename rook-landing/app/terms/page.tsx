import type { Metadata } from "next";
import Link from "next/link";
import { LegalPage, LegalSection } from "@/components/legal-page";

export const metadata: Metadata = {
  alternates: { canonical: "/terms" },
  title: "Terms · Rook",
  description: "The terms for using Rook and buying Rook Pro.",
};

export default function TermsPage() {
  return (
    <LegalPage title="Terms">
      <LegalSection>
        <p>
          Rook is a notes app for macOS made by Maryam Touimi Benjelloun. These
          terms cover the app, this website, and Rook Pro. By using Rook you
          agree to them.
        </p>
      </LegalSection>

      <LegalSection title="The app">
        <p>
          Rook is free to download and use. You may install it on the Macs you
          own or use.
        </p>
        <p>
          Your notes are yours. They are stored on your Mac, and we have no
          access to them. See the{" "}
          <Link href="/privacy">
            privacy page
          </Link>{" "}
          for what the app does and does not collect.
        </p>
      </LegalSection>

      <LegalSection title="Rook Pro">
        <p>
          <Link href="/pricing">Rook Pro</Link> is coming soon. A one-time
          purchase will unlock additional features without a subscription.
        </p>
        <p>
          A purchase on this website gives you a license key for your own use.
          Please don&apos;t share or resell it. A purchase on the Mac App Store
          is tied to your Apple Account. Each purchase unlocks Pro in the version you bought it for.
        </p>
        <p>
          For website purchases, Rook checks your purchase once on each Mac,
          after the 14-day refund period. This happens by itself when the Mac
          has internet, even if app updates are off. If Rook can’t check within
          21 days of purchase, Pro stops working on that Mac until it connects.
          Your notes stay available. After the check, Pro works without internet.
        </p>
      </LegalSection>

      <LegalSection title="Payments">
        <p>
          Purchases on this website are processed by Paddle, our reseller and
          merchant of record. Paddle handles payment, tax and receipts, and its{" "}
          <a href="https://www.paddle.com/legal/buyer-terms">buyer terms</a> apply to the order. Purchases on the Mac App Store are
          processed by Apple under Apple&apos;s terms.
        </p>
        <p>
          Refunds are covered on the{" "}
          <Link href="/refunds">
            refunds page
          </Link>
          .
        </p>
      </LegalSection>

      <LegalSection title="Fair use">
        <p>
          Don&apos;t use Rook to break the law, and don&apos;t try to bypass
          licensing or interfere with the website or its services.
        </p>
      </LegalSection>

      <LegalSection title="No warranty">
        <p>
          Rook is provided as is. We work to keep it reliable, but we can&apos;t
          promise it will be free of errors or fit a particular purpose. Keep
          backups of notes that matter to you.
        </p>
        <p>
          To the extent the law allows, our liability for any claim related to
          Rook is limited to the amount you paid for it.
        </p>
      </LegalSection>

      <LegalSection title="Changes">
        <p>
          If these terms change in a way that matters, we&apos;ll update this
          page and the date above.
        </p>
      </LegalSection>

      <LegalSection title="Contact">
        <p>
          Maryam Touimi Benjelloun
          <br />
          <a href="mailto:hello@userook.app">
            hello@userook.app
          </a>
        </p>
      </LegalSection>
    </LegalPage>
  );
}
