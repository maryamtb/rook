import { PolicyLinks } from "@/components/legal-page";
import { DISCORD_URL } from "@/lib/constants";
import Image from "next/image";
import Link from "next/link";
import { GitHubIcon, XIcon } from "@/components/icons";

export function Footer() {
  return (
    <footer className="pt-12 pb-10 bg-muted/20 border-t border-border/40">
      <div className="max-w-[1200px] mx-auto px-6">
        <div className="flex flex-col items-start gap-6 lg:flex-row lg:items-center lg:justify-between">
          <Link href="/" className="flex shrink-0 items-center gap-3" aria-label="Rook home">
            <Image src="/icon-128.png" alt="" width={40} height={40} className="rounded-[9px] shrink-0" />
            <div className="flex flex-col leading-[1.35]">
              <span className="text-[15px] font-mono font-semibold text-foreground">Rook</span>
              <span className="text-[12.5px] font-mono text-muted-foreground/80">Notes that speak code</span>
            </div>
          </Link>
          <div className="flex flex-wrap items-center justify-start gap-x-4 gap-y-2 text-xs text-muted-foreground/80 lg:justify-end lg:gap-5 [&_a:hover]:text-foreground">
            <Link href="/mcp" className="hover:text-foreground transition-colors">Rook MCP</Link>
            <a href={DISCORD_URL} target="_blank" rel="noopener noreferrer" className="hover:text-foreground transition-colors">Discord</a>
            <a href="https://github.com/maryamtb/rook/tree/main/community-notes" target="_blank" rel="noopener noreferrer" className="hover:text-foreground transition-colors">Cheatsheets</a>
            <Link href="/changelog" className="hover:text-foreground transition-colors">Changelog</Link>
            <PolicyLinks />
            <a href="https://dev.to/mimobenjo/why-i-stopped-using-apple-notes-for-my-code-notes-110p" target="_blank" rel="noopener noreferrer" className="hover:text-foreground transition-colors">Blog</a>
            <a href="mailto:hello@userook.app" className="hover:text-foreground transition-colors">hello@userook.app</a>
            <div className="flex items-center gap-3 text-muted-foreground/60 sm:ml-2">
              <a
                href="https://x.com/userookapp"
                target="_blank"
                rel="noopener noreferrer"
                aria-label="X"
                className="hover:text-foreground transition-colors"
              >
                <XIcon className="size-3.5" />
              </a>
              <a
                href="https://github.com/maryamtb/rook"
                target="_blank"
                rel="noopener noreferrer"
                aria-label="GitHub"
                className="hover:text-foreground transition-colors"
              >
                <GitHubIcon className="size-3.5" />
              </a>
            </div>
          </div>
        </div>
      </div>
    </footer>
  );
}
