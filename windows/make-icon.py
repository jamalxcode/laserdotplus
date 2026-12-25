"""The Windows icon (AppIcon.ico) from the Mac app's icon (app/Resources/AppIcon.png),
at every size Windows asks for. Run it again when the Mac icon changes."""
from pathlib import Path
from PIL import Image

root = Path(__file__).resolve().parent.parent
src = Image.open(root / "app/Resources/AppIcon.png").convert("RGBA")
sizes = [(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 96, 128, 256)]
src.save(root / "windows/LaserdotPlus/AppIcon.ico", sizes=sizes)
print("windows/LaserdotPlus/AppIcon.ico:", ", ".join(str(s[0]) for s in sizes))
