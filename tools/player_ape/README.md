# Player ape model generator

`models/player_ape.glb` (the in-game, headless first-person variant) is generated procedurally:

    GAME=1 DATADIR=out python3 make_ape.py 0.015 3000      # smooth-union body + fur tufts + skin weights
    DATADIR=out OUTGLB=res://player_ape.glb godot --headless   # export_glb.gd.txt (rename to .gd) writes the rigged GLB

Without `GAME=1` the full model with its round smiling face is built. Original design, no third-party assets.
