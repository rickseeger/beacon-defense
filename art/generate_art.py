#!/usr/bin/env python3
"""Generate G29 Beacon Defense art via OpenAI Images API (gpt-image-2).

Reads OPENAI_API_KEY from ~/.hermes/.env, writes every asset as a real PNG,
and emits art/CHARACTER_SHEET.md from the SAME constants used in the prompts,
so the committed sheet and the actual generation text can never drift apart.
"""
import base64, json, os, re, sys, time, urllib.request, urllib.error

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENV_PATH = os.path.expanduser("~/.hermes/.env")
MODEL = "gpt-image-2"
SIZE = "1024x1024"

# --- Shared style block, reused VERBATIM in every prompt ---------------------
STYLE = (
    "Grimdark storybook illustration, hand-painted dark fantasy game asset. "
    "Painterly gouache and ink on textured parchment, deep charcoal shadows, "
    "cold pale moonlight against warm torchlight glow, muted desaturated palette "
    "with one warm amber accent and one cold cyan accent, strong "
    "torchlight-versus-void contrast, clean bold readable sprite silhouette for a "
    "top-down tower-defense game, single centered subject on a plain near-black "
    "void background, no text, no watermark, no border, no frame."
)

# --- Per-asset descriptors (id -> dict with rel path and prompt body) --------
ASSETS = [
    ("archer",       "towers/archer.png",
        "a tall weathered timber-and-stone watchtower with a hooded archer standing at the top drawing a longbow, a nocked arrow tipped with a faint amber ember, warm torchlight glowing from a brazier at the tower's base, jagged wooden shingles and mossy stone."),
    ("mage",         "towers/mage.png",
        "a slender dark-stone arcane spire wreathed in faint glowing cyan runes, a robed mage standing before it with a hovering crystal orb of cold cyan light spilling upward, arcane sigils carved into the stone."),
    ("artillery",    "towers/artillery.png",
        "a heavy black-iron siege mortar cannon mounted on a riveted stone emplacement, the muzzle smoking faintly and glowing warm amber, stacked iron cannonballs beside it."),
    ("barracks",     "towers/barracks.png",
        "a low squat stone keep with a tattered war banner and a warm torch beside its iron-bound door, two armored foot-soldiers standing guard at the gate."),
    ("grunt",        "enemies/grunt.png",
        "a hunched shambling void-corrupted humanoid with ragged grey skin, long clawed fingers, and hollow faintly-glowing eyes, low and menacing, shambling forward."),
    ("fast",         "enemies/fast.png",
        "a lean loping shadow-beast skirmisher with elongated limbs, a low crouched gait, and wispy motion-blur trailing behind it, sharp claws and a hungry snarl."),
    ("armored",      "enemies/armored.png",
        "a hulking brute in heavy black iron plate armor with a cracked greathelm, massive spiked pauldrons, slow and inexorable, a faint amber glint on its steel."),
    ("flying",       "enemies/flying.png",
        "a bat-winged void wraith with tattered membrane wings and a trailing tail, hovering in midair, a cold cyan glow in its chest, claws reaching downward."),
    ("boss",         "enemies/boss.png",
        "a towering abyssal behemoth lord with dark flame wreathed around its crown and shoulders, massive and dominant, ground-shaking presence, cold cyan eyes in a shadowed face."),
    ("core",         "core.png",
        "a luminous cyan crystal beacon floating above a weathered circular stone pedestal, radiating cold light that pierces the surrounding dark, the last light against the void."),
    ("terrain",      "terrain.png",
        "a top-down dark fantasy battlefield ground texture, weathered grey stone and dark earth with patches of dead grass and faint cracks, muted grimdark palette, flat and readable as a tower-defense game board, empty ground with no path, no characters, no buildings."),
    ("blocker",      "blocker/soldier.png",
        "a grim armored foot-soldier with a round shield and a short sword, standing ready, warm torchlight glinting on his steel, tattered cloth tabard, resolute stance."),
]

def load_key():
    with open(ENV_PATH) as f:
        for line in f:
            if line.startswith("OPENAI_API_KEY="):
                return line.strip().split("=", 1)[1]
    raise SystemExit("OPENAI_API_KEY not found in " + ENV_PATH)

def write_character_sheet():
    lines = ["# Beacon Defense — Character Sheet (art direction lock)",
             "",
             "Visual style: **GRIMDARK STORYBOOK** — hand-painted dark fantasy, "
             "torchlight-vs-void contrast, classic tower-defense readability.",
             "",
             "## Shared style block (reused verbatim in every prompt)",
             "",
             "> " + STYLE,
             "",
             "## Assets",
             ""]
    for name, path, desc in ASSETS:
        lines.append("### `%s` — `res://art/%s`" % (name, path))
        lines.append("")
        lines.append("Prompt: `%s %s`" % (STYLE, desc))
        lines.append("")
    lines.append("Generation: OpenAI Images API, model `%s`, size `%s`, "
                 "decoded from `data[0].b64_json` to PNG (script: `art/generate_art.py`)."
                 % (MODEL, SIZE))
    with open(os.path.join(REPO, "art", "CHARACTER_SHEET.md"), "w") as f:
        f.write("\n".join(lines) + "\n")

def generate(api_key, name, path, desc):
    prompt = STYLE + " " + desc
    body = json.dumps({"model": MODEL, "prompt": prompt, "size": SIZE, "n": 1}).encode()
    req = urllib.request.Request(
        "https://api.openai.com/v1/images/generations",
        data=body,
        headers={"Content-Type": "application/json",
                 "Authorization": "Bearer " + api_key})
    last_err = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=300) as r:
                resp = json.loads(r.read().decode())
            if "error" in resp:
                last_err = resp["error"].get("message", str(resp["error"]))
                raise RuntimeError(last_err)
            b64 = resp["data"][0]["b64_json"]
            png = base64.b64decode(b64)
            out = os.path.join(REPO, "art", path)
            os.makedirs(os.path.dirname(out), exist_ok=True)
            with open(out, "wb") as f:
                f.write(png)
            assert png[:8] == b"\x89PNG\r\n\x1a\n", "bad PNG magic"
            return out, len(png)
        except Exception as e:  # noqa: BLE001
            last_err = str(e)
            time.sleep(3 * (attempt + 1))
    raise RuntimeError("%s: %s" % (name, last_err))

def main():
    key = load_key()
    write_character_sheet()
    results = []
    for name, path, desc in ASSETS:
        out, size = generate(key, name, path, desc)
        results.append((name, path, size))
        print("OK %-10s %-24s %8d bytes" % (name, path, size), flush=True)
    print("---- summary ----")
    for name, path, size in results:
        print("%-10s %s  %d" % (name, path, size))
    print("TOTAL %d assets" % len(results))

if __name__ == "__main__":
    main()
