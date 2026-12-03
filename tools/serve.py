# Serves a folder over HTTP on 127.0.0.1 for the browser tests, as
# `python3 -m http.server` does, with a longer queue of connections.
# The queue of http.server is 5, and a page that starts many apps at
# once (the cards of the home page, each with its fonts) asks for more:
# macOS then resets the connections past the queue, and the page sees
# "Failed to fetch".
#
#   python3 -I tools/serve.py PORT DIR
#
# SPDX-License-Identifier: BSD-2-Clause
import functools
import http.server
import sys


class Server(http.server.ThreadingHTTPServer):
    request_queue_size = 128


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


port, folder = int(sys.argv[1]), sys.argv[2]
Server(("127.0.0.1", port), functools.partial(Quiet, directory=folder)).serve_forever()
