# Developing Gossip

You need the [DroppyKit](https://getdroppy.app/docs/droppykit) CLI.

```bash
export PYTHONDONTWRITEBYTECODE=1
droppykit run        # open it in Droppy's Settings panel
droppykit build      # produce .build/Gossip.droplet
droppykit validate   # the checks the Store runs
swift test --package-path Tests
```

Regenerate the sample screenshots and the Dynamic Island crops for the README:

```bash
GOSSIP_SAMPLE_HUD_OPEN=1 droppykit run -- --shots ./shots --report ./shots/report.json --shot-height 1350 -useFlatButtons YES
sips -c 418 984 --cropOffset 1196 832 shots/shelf-widget.png --out shots/island-home.png
sips -c 254 684 --cropOffset 1819 983 shots/hud.png --out shots/island-hud.png
```

`AGENTS.md` is the brief for coding agents, and `.mcp.json` /
`.cursor/mcp.json` connect the DroppyKit MCP server. Run `droppykit agent` to
point them at your DroppyKit checkout.

## Releasing

1. Bump `version` in `droplet.json` and add the entry to `CHANGELOG.md`.
2. Build from a clean checkout, so nothing uncommitted ends up in the bundle,
   and publish a release whose tag matches the version:

```bash
droppykit build
ditto -c -k --keepParent .build/Gossip.droplet Gossip.droplet.zip
shasum -a 256 Gossip.droplet.zip > Gossip.droplet.zip.sha256
gh release create v1.8.0 Gossip.droplet.zip Gossip.droplet.zip.sha256 --title 1.8.0
```
