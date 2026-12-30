project(
    'bluetooth',
    'vala', 'c',
    version: '27.0',
    meson_version : '>= 0.58'
)

gettext_name = 'org.orbylis.panel.' + meson.project_name()
gnome = import('gnome')
i18n = import('i18n')

prefix = get_option('prefix')
datadir = prefix / get_option('datadir')
libdir = prefix / get_option('libdir')

add_global_arguments('-DGETTEXT_PACKAGE="@0@"'.format(gettext_name), language:'c')

add_project_arguments('-DG_LOG_DOMAIN="org.orbylis.panel.bluetooth"', language:'c')

gresource = gnome.compile_resources(
    'gresource',
    'data' / 'gresource.xml',
    source_dir: 'data'
)

wingpanel_dep = dependency('orbylispanel')
wingpanel_indicatorsdir = wingpanel_dep.get_variable('indicatorsdir', pkgconfig_define: ['libdir', libdir])

config_data = configuration_data()
config_data.set_quoted('LOCALEDIR', prefix / get_option('localedir'))
config_data.set_quoted('GETTEXT_PACKAGE', gettext_name)
config_file = configure_file(
    input: 'src/Config.vala.in',
    output: '@BASENAME@',
    configuration: config_data
)

plugin_sources = files(
    'src/Indicator.vala',
    'src/Services/Adapter.vala',
    'src/Services/Device.vala',
    'src/Services/Manager.vala',
    'src/Services/ObexManager.vala',
    'src/Services/Transfer.vala',
    'src/Widgets/Device.vala',
    'src/Widgets/DisplayWidget.vala',
    'src/Widgets/PopoverWidget.vala',
    'src/Widgets/Symbol.vala'
)

plugin_deps = [
    dependency('glib-2.0'),
    dependency('gobject-2.0'),
    dependency('granite-9', version: '>=9.0.0'),
    dependency('gtk4', version: '>=4.22'),
    wingpanel_dep
]

shared_module(
    meson.project_name(),
    plugin_sources,
    config_file,
    gresource,
    dependencies: plugin_deps,
    install: true,
    install_dir : wingpanel_indicatorsdir
)

# The indicator's own sources, built into a program that runs it against fake services
test_program = executable(
    'test-indicator',
    plugin_sources, config_file, gresource, files('tests/indicator-test.vala', 'tests/Stall.vala', 'tests/speed-test.vala'),
    dependencies: plugin_deps,
    build_by_default: false
)

subdir('tests')

subdir('data')
subdir('po')

gnome.post_install(glib_compile_schemas: true)
