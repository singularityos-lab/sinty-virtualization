namespace Sinty.Windows {

    public class InstallDialog : Singularity.Widgets.ConfirmDialog {
        private const int ICON_SIZE = 64;

        private Singularity.Remote.GuestLink link;
        private FileInputStream package_stream;
        private Gtk.Box progress;
        private ulong waiting;

        public InstallDialog (Gtk.Application app,
                              Singularity.Remote.GuestLink link,
                              Singularity.Remote.GuestApp described,
                              FileInputStream package_stream) {
            base (app, _("Install %s?").printf (described.label), null,
                  _("It is added to your Android apps and opens in a window of its own."),
                  _("Install"), ActionStyle.SUGGESTED);
            this.link = link;
            this.package_stream = package_stream;
            closes_on_primary = false;

            var icon = picture_of (described.icon);
            if (icon != null) custom_area.append (icon);
            var name = new Gtk.Label (described.package_name);
            name.add_css_class ("dim-label");
            name.add_css_class ("caption");
            name.selectable = true;
            custom_area.append (name);

            progress = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            progress.halign = Gtk.Align.CENTER;
            progress.visible = false;
            var spinner = new Gtk.Spinner ();
            spinner.spinning = true;
            progress.append (spinner);
            progress.append (new Gtk.Label (_("Installing…")));
            custom_area.append (progress);

            response.connect (on_response);
            focus_primary ();
        }

        private static Gtk.Widget? picture_of (Bytes data) {
            if (data.get_size () == 0) return null;
            try {
                var texture = Gdk.Texture.from_bytes (data);
                var image = new Gtk.Image.from_paintable (texture);
                image.pixel_size = ICON_SIZE;
                return image;
            } catch (Error e) {
                return null;
            }
        }

        private void on_response (Response answer) {
            if (answer != Response.PRIMARY) return;
            var descriptor = package_stream as FileDescriptorBased;
            if (descriptor == null) {
                fail (_("The package cannot be read."));
                return;
            }
            waiting = link.installed.connect (on_installed);
            try {
                link.install (descriptor.get_fd ());
            } catch (Error e) {
                link.disconnect (waiting);
                fail (e.message);
                return;
            }
            primary_sensitive = false;
            has_cancel = false;
            closable = false;
            progress.visible = true;
        }

        private void on_installed (bool done, string message) {
            link.disconnect (waiting);
            close_package ();
            var app = application;
            destroy ();
            if (done) return;
            show_failure (app, message);
        }

        private void fail (string message) {
            close_package ();
            var app = application;
            destroy ();
            show_failure (app, message);
        }

        private void close_package () {
            try {
                package_stream.close ();
            } catch (Error e) {
            }
        }

        private static void show_failure (Gtk.Application? app, string message) {
            if (app == null) return;
            var notice = new Singularity.Widgets.ConfirmDialog.message (
                app, _("The app could not be installed"), null,
                message != "" ? message : _("Android did not say why."));
            notice.present ();
        }
    }
}
