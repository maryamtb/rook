import type { Metadata } from "next";
import { LegalPage, LegalSection } from "@/components/legal-page";

export const metadata: Metadata = {
  alternates: { canonical: "/refunds" },
  title: "Refunds · Rook",
  description: "How refunds work for Rook Pro.",
};

export default function RefundsPage() {
  return (
    <LegalPage title="Refunds">
      <LegalSection>
        <p>
          Rook Pro is coming soon. When it launches, you can request a full
          refund within 14 days of buying Pro on this website. This policy
          does not limit your rights under applicable law.
        </p>
      </LegalSection>

      <LegalSection title="Bought on userook.app">
        <p>
          Email{" "}
          <a href="mailto:hello@userook.app">
            hello@userook.app
          </a>{" "}
          from the address you used at checkout, or visit <a href="https://paddle.net/">Paddle support</a>.
          Refunds go back to the original payment method.
        </p>
        <p>
          After a full refund, Pro access ends when Rook receives the updated
          refund list during purchase confirmation or an app update check.
          Your notes stay on your Mac.
        </p>
      </LegalSection>

      <LegalSection title="Bought on the Mac App Store">
        <p>
          Apple handles refunds for App Store purchases. Request one at{" "}
          <a href="https://reportaproblem.apple.com">
            reportaproblem.apple.com
          </a>
          .
        </p>
      </LegalSection>
    </LegalPage>
  );
}
