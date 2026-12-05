project('sinty-windows', ['vala', 'c'],
  version: '0.1.0',
  meson_version: '>= 0.59.0'
)

add_project_arguments('-DGETTEXT_PACKAGE="sinty-windows"', language: 'c')

executable('sinty-windows',
  files('src/app_entries.vala', 'src/head_window.vala', 'src/install_dialog.vala', 'src/main.vala'),
  dependencies: [
    dependency('gtk4'),
    dependency('gdk-pixbuf-2.0'),
    dependency('gtk4-wayland'),
    dependency('gee-0.8'),
    dependency('gio-unix-2.0'),
    dependency('singularity-1.0'),
    dependency('singularity-system-1.0'),
  ],
  install: true
)

install_data('data/dev.sinty.virtualization.windows.desktop',
  install_dir: get_option('datadir') / 'applications'
)
