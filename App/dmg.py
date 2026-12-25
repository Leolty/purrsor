# Layout of the disk image, for dmgbuild. Sizes are in points.
format = "UDZO"
files = ["build/Cat Cat Cursor.app"]
symlinks = {"Applications": "/Applications"}
icon = "App/AppIcon.icns"
background = "App/dmg-background.tiff"
window_rect = ((240, 240), (600, 380))
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 112
text_size = 13
icon_locations = {"Cat Cat Cursor.app": (160, 176), "Applications": (440, 176)}
