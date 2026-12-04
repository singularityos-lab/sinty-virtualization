namespace Sinty.Windows {

    public class App : Singularity.Application {
        private Singularity.Remote.GuestLink? link;
        private AppEntries entries = new AppEntries ();

        public App () {
            base ("dev.sinty.virtualization.windows", ApplicationFlags.HANDLES_COMMAND_LINE);
        }

        protected override int command_line (ApplicationCommandLine line) {
            var args = line.get_arguments ();
            if (args.length == 3 && args[1] == "--launch") return launch (line, args[2]);
            if (args.length != 2 || args[1].has_prefix ("-")) {
                line.printerr ("usage: sinty-windows SOCKET\n       sinty-windows --launch PACKAGE\n");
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

        private int serve (ApplicationCommandLine line, string path) {
            link = new Singularity.Remote.GuestLink (path);
            link.head_opened.connect ((session) => new HeadWindow (this, session).present ());
            link.apps_changed.connect ((apps) => entries.update (apps));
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
