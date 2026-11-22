"""novnc-proxy.py: websockify, as ade-computer-start runs it, with no directory listings.

websockify 0.10 (Ubuntu 24.04's) has the server setting file_only but no command-line flag for it; this sets the same
behaviour (a folder without an index answers 404) and then runs websockify's own command line with the arguments given.
"""
import sys

from websockify import websocketproxy, websockifyserver


def no_listing(self, path):
    self.send_error(404, "No such file")


websockifyserver.WebSockifyRequestHandler.list_directory = no_listing
sys.argv[0] = "websockify"
websocketproxy.websockify_init()
