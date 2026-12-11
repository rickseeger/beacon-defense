# Audio Attribution — G29 Beacon Defense

Sound style (locked by Rick): **DARK CINEMATIC** — orchestral stings, deep
drones, choral accents for the void horde, clean impact hits.

Every file below is a **real, curated sample** sourced from free archives
(OpenGameArt). No sound is synthesized (no generated sine/beep tones). All
files were normalized to 16-bit / 44.1 kHz PCM WAV for a consistent project
import; where the source was FLAC the conversion is lossless, and where it was
Vorbis (OGG) the transcoding is noted. Trims/loops are described per file.

## Files

| File | Role (game event) | Source / Author | License | Source URL |
|------|-------------------|-----------------|---------|------------|
| `tower_shoot.wav` | tower shoot (archer/mage) — dark launch whoosh | "Swishes Sound Pack" — artisticdude (swish-9.wav) | CC0 | https://opengameart.org/content/swishes-sound-pack |
| `tower_shoot_artillery.wav` | tower shoot (artillery) — cannon boom | "Explosion" — TinyWorlds (explosion.wav) | CC0 | https://opengameart.org/content/explosion-0 |
| `hit.wav` | projectile impact — clean impact hit | "100 CC0 SFX #2" — rubberduck (sfx100v2_hit_01.ogg, transcoded Vorbis->WAV) | CC0 | https://opengameart.org/content/100-cc0-sfx-2 |
| `build.wav` | tower placed — stone/construction thud | "100 CC0 SFX #2" — rubberduck (sfx100v2_stones_02.ogg, transcoded Vorbis->WAV) | CC0 | https://opengameart.org/content/100-cc0-sfx-2 |
| `sell.wav` | tower sold — removal whoosh | "Swishes Sound Pack" — artisticdude (swish-11.wav) | CC0 | https://opengameart.org/content/swishes-sound-pack |
| `wave_clear.wav` | wave cleared — choral accent | "Fantasy Choir-3 orchestral pieces" — cesisco (Fantasy Choir 1.wav, trimmed to a 4 s accent) | CC0 | https://opengameart.org/content/fantasy-choir-3-orchestral-pieces |
| `core_damaged.wav` | core takes damage — deep low boom | "Muffled Distant Explosion" — NenadSimic | CC0 | https://opengameart.org/content/muffled-distant-explosion |
| `victory.wav` | run victory — orchestral stinger | "Orchestral Stinger - Dramatic Entrance" — tcarisland | CC-BY 4.0 | https://opengameart.org/content/orchestral-stinger-dramatic-entrance |
| `game_over.wav` | core destroyed — rolling thunder/doom | "100 CC0 SFX #2" — rubberduck (sfx100v2_thunder_01.ogg, transcoded Vorbis->WAV) | CC0 | https://opengameart.org/content/100-cc0-sfx-2 |
| `ambient_bed.wav` | looping ambient/music bed — dark drone | "Dark Ambient Drone" — Tsorthan Grove (dark_ambient_drone_loop.flac, trimmed to a seamless 60 s loop) | CC0 | https://opengameart.org/content/dark-ambient-drone |

## License notes

- **CC0** (public domain / no rights reserved): no attribution required, but the
  authors are credited above in good faith.
- **CC-BY 4.0** (`victory.wav`): requires attribution. Credit:
  *"Orchestral Stinger - Dramatic Entrance" by tcarisland, CC-BY 4.0,
  https://opengameart.org/content/orchestral-stinger-dramatic-entrance*.

## Processing (transparency)

- All sources are genuine recordings (field/Foley/instrument); none were
  synthesized by us.
- Format normalization only: 24-bit FLAC/WAV and 48 kHz Vorbis sources were
  resampled to 44.1 kHz and re-quantized to 16-bit PCM (lossless where the
  source was already lossless).
- `hit.wav`, `build.wav`, `game_over.wav` originate from Vorbis (OGG) sources
  and were transcoded to WAV (lossy source -> PCM container, no added
  generation).
- `wave_clear.wav` is a 4-second excerpt of "Fantasy Choir 1" selected by a
  loudness-peak scan (the loudest choral swell) — the specific accent moment is
  an automated pick, pending Rick's subjective playtest verdict.
- `ambient_bed.wav` is a seamless 60-second loop built from the author's
  "loop" file using a 1-second tail-to-head crossfade; loop continuity was
  verified numerically (loop-point sample delta = 0).
