namespace Sinty.Windows {

    public class App : Singularity.Application {
        private Singularity.Remote.GuestLink? link;
        private string path;

        public App (string path) {
            base ("dev.sinty.virtualization.windows", ApplicationFlags.NON_UNIQUE);
            this.path = path;
        }

        protected override void activate () {
            if (link != null) return;
            link = new Singularity.Remote.GuestLink (path);
            link.head_opened.connect ((session) => new HeadWindow (this, session).present ());
            link.closed.connect ((error) => {
                if (error != null) warning ("%s", error.message);
                release ();
            });
            try {
                link.start ();
                hold ();
            } catch (Error e) {
                warning ("%s: %s", path, e.message);
            }
        }
    }

    public int main (string[] args) {
        if (args.length != 2) {
            printerr ("usage: sinty-windows SOCKET\n");
            return 2;
        }
        return new App (args[1]).run (null);
    }
}
