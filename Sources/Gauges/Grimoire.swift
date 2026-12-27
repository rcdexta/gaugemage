import Foundation

/// The spells that come with GaugeMage. They join what the chip does with what the agents do.
/// The user reads and casts them like every other spell, and can edit their scripts.
enum Grimoire {
  /// The folders where Claude Code and Codex keep their sessions. Some people have more than one for Claude Code.
  static let sessions = ["~/.claude*/projects", "~/.codex/sessions"]
  private static var history: String {
    Paths.history.path.replacingOccurrences(of: NSHomeDirectory() + "/", with: "~/")
  }

  /// The session files also hold the conversations, so the user must know what a spell takes from them.
  private static let counts = "It takes only token counts and times from the session files."

  /// Reads the token counts, not the text. A session file can be larger than 1 GB, so only its end is read.
  private static let answers = #"""
    import glob, json, os, sys, time
    from datetime import datetime

    def answers(since):  # One row per answer of Claude Code or Codex.
        rows, home = {}, os.path.expanduser("~")
        for path in glob.glob(home + "/.claude*/projects/**/*.jsonl", recursive=True) \
                  + glob.glob(home + "/.codex/sessions/**/*.jsonl", recursive=True):
            if os.path.getmtime(path) < since: continue
            with open(path, "rb") as f:
                f.seek(max(0, os.path.getsize(path) - 40_000_000))
                for line in f:
                    if b'"output_tokens"' not in line: continue
                    try: row = json.loads(line)
                    except ValueError: continue  # The first line can be cut.
                    at = datetime.fromisoformat(row["timestamp"].replace("Z", "+00:00")).timestamp()
                    if at < since: continue
                    if row["type"] == "assistant":
                        key, use = row["message"]["id"], row["message"]["usage"]
                        cached = use.get("cache_read_input_tokens") or 0
                        sent = cached + use["input_tokens"] + (use.get("cache_creation_input_tokens") or 0)
                    elif row["type"] == "event_msg" and (row["payload"].get("info") or {}).get("last_token_usage"):
                        info = row["payload"]["info"]
                        key, use = path + str(info["total_token_usage"]["total_tokens"]), info["last_token_usage"]
                        cached, sent = use["cached_input_tokens"], use["input_tokens"]
                    else: continue
                    written = max(use["output_tokens"], rows[key]["written"] if key in rows else 0)
                    rows[key] = dict(at=at, sent=sent, cached=cached, written=written, helper=row.get("isSidechain"))
        return list(rows.values())

    """#
  private static func python(_ body: String) -> String {
    "/usr/bin/python3 -I - <<'EOF'\n" + answers + "\n" + body + "\nEOF"
  }

  static let energyPerToken = Recipe(
    title: "Energy per token", sensor: .spell, chart: "line", unit: "mJ", symbol: "bolt.square",
    spell: Spell(
      script: python(
        #"""
        # GaugeMage records the watts of each agent, with all that it started, every 2 seconds.
        begin, joules, last = time.time() - 600, 0, None
        for path in sorted(glob.glob(os.path.expanduser("\#(history)/*.jsonl")))[-2:]:
            with open(path, "rb") as f:
                f.seek(max(0, os.path.getsize(path) - 12_000_000))
                for line in f:
                    if b'"agents"' not in line: continue
                    try: row = json.loads(line)
                    except ValueError: continue
                    now, agents = row["date"] + 978307200, row["power"]["agents"]
                    if now < begin: continue
                    watts = sum(a["p"] + a["e"] + a["g"] for name, a in agents.items() if name in ("Claude Code", "Codex"))
                    first = now if last is None else first
                    joules += watts * min(9, now - (last or now))
                    last = now
        if last is None or last - first < 60: sys.exit("GaugeMage needs a minute of its own recording first.")
        written = sum(a["written"] for a in answers(first))
        if not written: sys.exit("Claude Code and Codex wrote no tokens in the last 10 minutes.")
        print(1000 * joules / written)
        """#), every: 60, reads: sessions + [history],
      note: "Energy that Claude Code and Codex used on this Mac in the last 10 minutes, with all that they ran, for each token that they wrote. \(counts)"))

  static let tokensPerMinute = Recipe(
    title: "Tokens per minute", sensor: .spell, chart: "line", unit: "tokens", symbol: "text.word.spacing",
    spell: Spell(
      script: python("print(sum(a[\"written\"] for a in answers(time.time() - 300)) / 5)"), every: 30, reads: sessions,
      note: "Tokens that all Claude Code and Codex sessions wrote per minute, over the last 5 minutes. \(counts)"))

  static let context = Recipe(
    title: "Newest context", sensor: .spell, chart: "line", unit: "tokens", symbol: "rectangle.stack",
    spell: Spell(
      script: python(
        """
        mine = [a for a in answers(time.time() - 3600) if not a["helper"]]
        if not mine: sys.exit("No session got an answer in the last hour.")
        latest = max(mine, key=lambda a: a["at"])
        print(latest["sent"] + latest["written"])
        """), every: 30, reads: sessions,
      note: "Tokens in the context of the session that got the latest answer from Claude Code or Codex. \(counts)"))

  static let cacheHits = Recipe(
    title: "Prompt cache hits", sensor: .spell, chart: "line", unit: "%", symbol: "arrow.triangle.2.circlepath",
    spell: Spell(
      script: python(
        """
        recent = answers(time.time() - 3600)
        if not recent: sys.exit("No session got an answer in the last hour.")
        print(100 * sum(a["cached"] for a in recent) / sum(a["sent"] for a in recent))
        """), every: 120, reads: sessions,
      note: "Part of the tokens sent to the model in the last hour that came from the prompt cache, for Claude Code and Codex. \(counts)"))
}
