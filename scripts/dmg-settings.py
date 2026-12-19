"""dmgbuild settings for the window people drag ShibaNotch out of. Run by scripts/make-dmg.sh.

The icon places match the gaps left in design/dmg/background.png (scripts/gen-dmg-background.py).
"""

root = defines["root"]  # noqa: F821

files = [f"{root}/build/ShibaNotch.app"]
symlinks = {"Applications": "/Applications"}
icon = f"{root}/design/logo/AppIcon.icns"

# dmgbuild folds background@2x.png beside it into one Retina image.
background = f"{root}/design/dmg/background.png"
# Finder counts the title bar in the height.
window_rect = ((200, 160), (680, 452))
default_view = "icon-view"
show_toolbar = False
show_sidebar = False
show_status_bar = False
show_tab_view = False
show_pathbar = False

icon_locations = {"ShibaNotch.app": (170, 148), "Applications": (510, 148)}
icon_size = 112
text_size = 13
label_pos = "bottom"
arrange_by = None
