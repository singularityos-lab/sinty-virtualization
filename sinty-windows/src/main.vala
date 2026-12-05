namespace Sinty.Windows {

    public class App : Singularity.Application {
        private Singularity.Remote.GuestLink? link;
        private AppEntries entries = new AppEntries ();
        private Singularity.Privacy.DeviceAccess microphone;
        private bool recording;

        public App () {
            base ("dev.sinty.virtualization.windows", ApplicationFlags.HANDLES_COMMAND_LINE);
        }

        protected override int command_line (ApplicationCommandLine line) {
            var args = line.get_arguments ();
            if (args.length == 3 && args[1] == "--launch") return launch (line, args[2]);
            if (args.length == 3 && args[1] == "--install") {
                return install (line, line.create_file_for_arg (args[2]));
            }
            if (args.length != 2 || args[1].has_prefix ("-")) {
                line.printerr ("usage: sinty-windows SOCKET\n       sinty-windows --launch PACKAGE\n" +
                               "       sinty-windows --install FILE\n");
                return 2;
            }
            if (link != null) {
                line.printerr ("sinty-windows already shows %s\n", link.path);
                return 1;
            }
            return serve (line, args[1]);
        }

        private int launch (ApplicationCommandLine line, string package_name) {
            if (link == null || !link.connected) {
                line.printerr ("sinty-windows: no guest is running\n");
                return 1;
            }
            if (!Singularity.Remote.GuestLink.valid_package (package_name)) {
                line.printerr ("sinty-windows: %s is not an app\n", package_name);
                return 2;
            }
            link.launch (package_name);
            return 0;
        }

        private int install (ApplicationCommandLine line, File package_file) {
            if (link == null || !link.connected) {
                line.printerr ("sinty-windows: no guest is running\n");
                return 1;
            }
            var path = package_file.get_path ();
            if (path == null) {
                line.printerr ("sinty-windows: %s is not a local file\n", package_file.get_uri ());
                return 2;
            }
            Singularity.Remote.GuestApp? described;
            FileInputStream stream;
            try {
                described = describe (path);
                stream = package_file.read ();
            } catch (Error e) {
                line.printerr ("sinty-windows: %s: %s\n", path, e.message);
                return 1;
            }
            if (described == null) {
                line.printerr ("sinty-windows: %s is not an Android app\n", path);
                return 1;
            }
            new InstallDialog (this, link, described, stream).present ();
            return 0;
        }

        private static Singularity.Remote.GuestApp? describe (string path) throws Error {
            var inspector = new Subprocess.newv ({ "sinty-apk", "inspect", path },
                SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            Bytes output;
            Bytes errors;
            inspector.communicate (null, null, out output, out errors);
            if (!inspector.get_successful ()) {
                var said = ((string) errors.get_data ()).make_valid ((ssize_t) errors.get_size ()).strip ();
                throw new IOError.INVALID_DATA (said != "" ? said : "cannot read the package");
            }
            return Singularity.Remote.GuestApp.parse (output.get_data ());
        }

        private async void ask_microphone () {
            bool? answer = yield microphone.kept ();
            if (answer == null) {
                answer = yield ask (_("Let Android apps use the microphone?"),
                    _("They hear it only while one of them records, and each app still asks Android for its own permission."));
                yield microphone.remember (answer);
            }
            if (link != null) link.allow_microphone (answer && recording);
        }

        private async bool ask (string title, string description) {
            var dialog = new Singularity.Widgets.ConfirmDialog (this, title, "audio-input-microphone", description,
                _("Allow"), Singularity.Widgets.ConfirmDialog.ActionStyle.SUGGESTED);
            dialog.cancel_label = _("Don't Allow");
            bool allowed = false;
            dialog.response.connect ((response) => {
                allowed = response == Singularity.Widgets.ConfirmDialog.Response.PRIMARY;
                ask.callback ();
            });
            dialog.present ();
            yield;
            return allowed;
        }

        private int serve (ApplicationCommandLine line, string path) {
            link = new Singularity.Remote.GuestLink (path);
            link.head_opened.connect ((session) => new HeadWindow (this, session).present ());
            link.apps_changed.connect ((apps) => entries.update (apps));
            microphone = new Singularity.Privacy.DeviceAccess (application_id, "microphone");
            microphone.changed.connect ((allowed) => {
                if (recording && link != null) link.allow_microphone (allowed);
            });
            link.microphone_wanted.connect ((wanted) => {
                recording = wanted;
                if (wanted) ask_microphone.begin ();
            });
            link.closed.connect ((error) => {
                if (error != null) warning ("%s", error.message);
                entries.clear ();
                release ();
            });
            try {
                link.start ();
                hold ();
            } catch (Error e) {
                line.printerr ("%s: %s\n", path, e.message);
                link = null;
                return 1;
            }
            return 0;
        }
    }

    public int main (string[] args) {
        return new App ().run (args);
    }
}
