# The window of the download, for dmgbuild. package.sh passes the app and the folder with the picture.
import os

app = defines["app"]  # noqa: F821
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
background = os.path.join(defines["art"], "window.png")  # noqa: F821
# 28 points of title bar on top of the 560 by 440 picture.
window_rect = ((200, 120), (560, 468))
default_view = "icon-view"
icon_size = 112
text_size = 13
icon_locations = {os.path.basename(app): (150, 178), "Applications": (410, 178)}
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
show_icon_preview = False
