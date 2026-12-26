// Minimal X11 client for tool/e2e_linux/run.sh, because there is no window manager or xdotool on the private X server.
//   xtool find  <title>                 prints the id of the first top level window with that title (exit 1 if none)
//   xtool geom  <id>                    prints "x y width height" of the window
//   xtool resize <id> <w> <h>           resizes the window
//   xtool move  <id> <x> <y>            moves the window
//   xtool close <id>                    sends WM_DELETE_WINDOW, as a window manager does when the close button is pressed
//   xtool light <id>                    prints the average brightness (0 to 255) of what the window shows
//   xtool count <title>                 prints how many top level windows have that title
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int title_matches(Display* d, Window w, const char* title) {
  char* name = NULL;
  int ok = 0;
  if (XFetchName(d, w, &name) && name) {
    ok = strcmp(name, title) == 0;
    XFree(name);
  }
  return ok;
}

// Collects windows below the root that have the title (GTK top levels are direct children of the root without a WM)
static int search(Display* d, Window root, const char* title, Window* first) {
  Window r, p, *kids = NULL;
  unsigned int n = 0;
  int count = 0;
  if (!XQueryTree(d, root, &r, &p, &kids, &n)) return 0;
  for (unsigned int i = 0; i < n; i++) {
    if (title_matches(d, kids[i], title)) {
      if (count == 0) *first = kids[i];
      count++;
    }
  }
  if (kids) XFree(kids);
  return count;
}

int main(int argc, char** argv) {
  if (argc < 3) return 2;
  Display* d = XOpenDisplay(NULL);
  if (!d) return 3;
  Window root = DefaultRootWindow(d);
  const char* cmd = argv[1];
  int status = 0;
  if (!strcmp(cmd, "find") || !strcmp(cmd, "count")) {
    Window w = 0;
    int n = search(d, root, argv[2], &w);
    if (!strcmp(cmd, "count")) printf("%d\n", n);
    else if (n > 0) printf("%lu\n", w);
    else status = 1;
  } else {
    Window w = strtoul(argv[2], NULL, 10);
    if (!strcmp(cmd, "geom")) {
      XWindowAttributes a;
      if (!XGetWindowAttributes(d, w, &a)) status = 1;
      else printf("%d %d %d %d\n", a.x, a.y, a.width, a.height);
    } else if (!strcmp(cmd, "resize") && argc == 5) {
      XResizeWindow(d, w, atoi(argv[3]), atoi(argv[4]));
    } else if (!strcmp(cmd, "move") && argc == 5) {
      XMoveWindow(d, w, atoi(argv[3]), atoi(argv[4]));
    } else if (!strcmp(cmd, "light")) {
      XWindowAttributes a;
      XImage* image = NULL;
      if (XGetWindowAttributes(d, w, &a)) image = XGetImage(d, w, 0, 0, a.width, a.height, AllPlanes, ZPixmap);
      if (!image) {
        status = 1;
      } else {
        unsigned long long sum = 0;
        for (int y = 0; y < a.height; y++) {
          for (int x = 0; x < a.width; x++) {
            unsigned long p = XGetPixel(image, x, y);
            sum += ((p >> 16 & 255) + (p >> 8 & 255) + (p & 255)) / 3;
          }
        }
        printf("%llu\n", sum / ((unsigned long long)a.width * a.height));
        XDestroyImage(image);
      }
    } else if (!strcmp(cmd, "close")) {
      XEvent e;
      memset(&e, 0, sizeof e);
      e.xclient.type = ClientMessage;
      e.xclient.window = w;
      e.xclient.message_type = XInternAtom(d, "WM_PROTOCOLS", False);
      e.xclient.format = 32;
      e.xclient.data.l[0] = XInternAtom(d, "WM_DELETE_WINDOW", False);
      e.xclient.data.l[1] = CurrentTime;
      XSendEvent(d, w, False, NoEventMask, &e);
    } else {
      status = 2;
    }
  }
  XSync(d, False);
  XCloseDisplay(d);
  return status;
}
