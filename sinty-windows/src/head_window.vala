namespace Sinty.Windows {

    public class HeadWindow : Singularity.Widgets.Window {
        private const uint KEY_BACK = 158;

        public Singularity.Remote.GuestSession session { get; construct; }

        public HeadWindow (Gtk.Application app, Singularity.Remote.GuestSession session) {
            Object (application: app, session: session);
        }

        construct {
            var display = new Singularity.Remote.RemoteDisplay ();
            display.session = session;
            display.hexpand = true;
            display.vexpand = true;
            display.fit = true;
            display.resize_remote = true;
            Singularity.Widgets.apply_bubble_inset (display, Singularity.Widgets.BUBBLE_BAND_HEIGHT, 0);
            set_content (display);
            add_bubble_icon ("go-previous-symbolic", _("Back"), () => back ());
            set_title (session.desktop_name);
            set_default_size (session.width, session.height + Singularity.Widgets.BUBBLE_BAND_HEIGHT);
            session.notify["desktop-name"].connect (() => set_title (session.desktop_name));
            session.closed.connect (() => destroy ());
            close_request.connect (() => {
                session.request_close ();
                return true;
            });
            ((Gtk.Widget) this).realize.connect (name_surface);
            session.notify["app-id"].connect (name_surface);
            session.notify["top-color"].connect (() => band_color = session.top_color);
            display.grab_focus ();
        }

        private void back () {
            session.send_key (0, KEY_BACK + 8, true);
            session.send_key (0, KEY_BACK + 8, false);
        }

        private void name_surface () {
            var toplevel = get_surface () as Gdk.Wayland.Toplevel;
            if (toplevel != null && session.app_id != "") toplevel.set_application_id (session.app_id);
        }
    }
}
