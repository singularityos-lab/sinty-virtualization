namespace Sinty.Windows {

    public class AppEntries : Object {
        private const string PREFIX = "sinty-virtualization.";
        private const string MARK = "X-Sinty-Guest-App";
        private const int[] SIZES = { 48, 64, 72, 96, 128, 144, 192, 256, 512 };
        private const int FALLBACK_SIZE = 192;

        private string applications = Path.build_filename (Environment.get_user_data_dir (), "applications");
        private string icons = Path.build_filename (Environment.get_user_data_dir (), "icons", "hicolor");

        public void update (GenericArray<Singularity.Remote.GuestApp> apps) {
            var kept = new GenericSet<string> (str_hash, str_equal);
            foreach (var app in apps) {
                try {
                    write (app);
                    kept.add (PREFIX + app.package_name);
                } catch (Error e) {
                    warning ("%s: %s", app.package_name, e.message);
                }
            }
            remove_except (kept);
        }

        public void clear () {
            remove_except (new GenericSet<string> (str_hash, str_equal));
        }

        private void write (Singularity.Remote.GuestApp app) throws Error {
            string id = PREFIX + app.package_name;
            bool has_icon = write_icon (id, app.icon);
            var entry = new KeyFile ();
            const string GROUP = "Desktop Entry";
            entry.set_string (GROUP, "Type", "Application");
            entry.set_string (GROUP, "Name", app.label);
            entry.set_string (GROUP, "Exec", "sinty-windows --launch " + app.package_name);
            entry.set_string (GROUP, "Icon", has_icon ? id : "application-x-executable");
            entry.set_string (GROUP, "StartupWMClass", id);
            entry.set_string (GROUP, "Categories", "Android;");
            entry.set_boolean (GROUP, MARK, true);
            DirUtils.create_with_parents (applications, 0755);
            entry.save_to_file (Path.build_filename (applications, id + ".desktop"));
        }

        private bool write_icon (string id, Bytes data) throws Error {
            if (data.get_size () == 0) return false;
            var loader = new Gdk.PixbufLoader ();
            try {
                loader.write_bytes (data);
                loader.close ();
            } catch (Error e) {
                try {
                    loader.close ();
                } catch (Error ignored) {
                }
                return false;
            }
            var picture = loader.get_pixbuf ();
            if (picture == null) return false;
            int size = fitting_size (picture.width, picture.height);
            if (picture.width != size || picture.height != size) {
                picture = picture.scale_simple (size, size, Gdk.InterpType.BILINEAR);
            }
            foreach (int other in SIZES) {
                if (other != size) FileUtils.unlink (icon_path (other, id));
            }
            var target = icon_path (size, id);
            DirUtils.create_with_parents (Path.get_dirname (target), 0755);
            picture.savev (target, "png", {}, {});
            return true;
        }

        private static int fitting_size (int width, int height) {
            if (width != height) return FALLBACK_SIZE;
            foreach (int size in SIZES) {
                if (size == width) return size;
            }
            return FALLBACK_SIZE;
        }

        private string icon_path (int size, string id) {
            return Path.build_filename (icons, "%dx%d".printf (size, size), "apps", id + ".png");
        }

        private void remove_except (GenericSet<string> kept) {
            Dir listing;
            try {
                listing = Dir.open (applications);
            } catch (Error e) {
                return;
            }
            string? name;
            while ((name = listing.read_name ()) != null) {
                if (!name.has_prefix (PREFIX) || !name.has_suffix (".desktop")) continue;
                string id = name.substring (0, name.length - ".desktop".length);
                if (kept.contains (id)) continue;
                string path = Path.build_filename (applications, name);
                var entry = new KeyFile ();
                try {
                    entry.load_from_file (path, KeyFileFlags.NONE);
                    if (!entry.get_boolean ("Desktop Entry", MARK)) continue;
                } catch (Error e) {
                    continue;
                }
                FileUtils.unlink (path);
                foreach (int size in SIZES) FileUtils.unlink (icon_path (size, id));
            }
        }
    }
}
