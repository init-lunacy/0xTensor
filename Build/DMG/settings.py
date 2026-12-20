"""Finder layout in logical points. Artwork.swift renders the same coordinate system."""
import os

application = os.environ["DMG_APP"]
artwork = os.environ["DMG_ARTWORK"]
format = "UDZO"
filesystem = "HFS+"
files = [application]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(application, "Contents", "Resources", "Max.icns")
background = os.path.join(artwork, "background.tiff")
window_rect = ((160, 120), (800, 520))
icon_locations = {"0xTensor.app": (220, 316), "Applications": (580, 316)}
icon_size = 112
text_size = 14
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
hide_extensions = []  # FinderInfo after signing invalidates strict code verification.
default_view = "icon-view"
show_icon_preview = False
include_icon_view_settings = True
include_list_view_settings = False
arrange_by = None
