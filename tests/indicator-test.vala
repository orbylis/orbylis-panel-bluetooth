// Runs the Bluetooth indicator against fake BlueZ and obexd services on a private bus

// How long the fakes take to answer, to show that nothing waits for them
public class Slow {
    public static int ms = 0;

    public static void pause () {
        Thread.usleep (AtomicInt.get (ref ms) * 1000);
    }
}

// Granite asks the portal for the colour scheme
[DBus (name = "org.freedesktop.portal.Settings")]
public class FakePortal : Object {
    public Variant read (string namespace, string key) throws Error {
        return new Variant.variant (value_of (key));
    }

    public Variant read_one (string namespace, string key) throws Error {
        return value_of (key);
    }

    public HashTable<string, HashTable<string, Variant>> read_all (string[] namespaces) throws Error {
        return new HashTable<string, HashTable<string, Variant>> (str_hash, str_equal);
    }

    private static Variant value_of (string key) {
        return key == "accent-color" ? new Variant ("(ddd)", 0.2, 0.4, 0.6) : new Variant.uint32 (0);
    }
}

[DBus (name = "org.bluez.Adapter1")]
public class FakeAdapter : Object {
    private bool _powered;
    [DBus (visible = false)]
    public int writes;

    public bool powered {
        get {
            return _powered;
        }
        set {
            Slow.pause ();
            _powered = value;
            AtomicInt.inc (ref writes);
        }
    }
}

[DBus (name = "org.bluez.Device1")]
public class FakeDevice : Object {
    public bool connected { get; set; }
    [DBus (visible = false)]
    public bool fail = false;
    [DBus (visible = false)]
    public unowned FakeBus bus;
    [DBus (visible = false)]
    public string path;

    [DBus (name = "Connect")]
    public void connect_device () throws Error {
        if (fail) {
            throw new IOError.FAILED ("Page timeout");
        }
        change_connected (true);
    }

    [DBus (name = "Disconnect")]
    public void disconnect_device () throws Error {
        change_connected (false);
    }

    [DBus (visible = false)]
    public void change_connected (bool value) {
        connected = value;
        bus.changed (path, "org.bluez.Device1", "Connected", new Variant.boolean (value));
    }
}

[DBus (name = "org.freedesktop.DBus.ObjectManager")]
public class FakeObjects : Object {
    private HashTable<ObjectPath, HashTable<string, HashTable<string, Variant>>> objects =
        new HashTable<ObjectPath, HashTable<string, HashTable<string, Variant>>> (str_hash, str_equal);

    public signal void interfaces_added (ObjectPath path, HashTable<string, HashTable<string, Variant>> interfaces);
    public signal void interfaces_removed (ObjectPath path, string[] interfaces);

    public HashTable<ObjectPath, HashTable<string, HashTable<string, Variant>>> get_managed_objects () throws Error {
        lock (objects) {
            return objects;
        }
    }

    [DBus (visible = false)]
    public void add (string path, string iface, HashTable<string, Variant> properties) {
        var interfaces = new HashTable<string, HashTable<string, Variant>> (str_hash, str_equal);
        interfaces[iface] = properties;
        lock (objects) {
            objects[new ObjectPath (path)] = interfaces;
        }
        interfaces_added (new ObjectPath (path), interfaces);
    }

    [DBus (visible = false)]
    public void remove (string path, string iface) {
        lock (objects) {
            objects.remove (new ObjectPath (path));
        }
        interfaces_removed (new ObjectPath (path), { iface });
    }
}

[DBus (name = "org.bluez.obex.Session1")]
public class FakeSession : Object {
    public string destination {
        owned get {
            Slow.pause ();
            return "AA:00";
        }
    }
}

[DBus (name = "org.bluez.obex.Agent1")]
public class FakeAgent : Object {
    private string[] asked = {};

    public void transfer_active (string session) throws Error {
        lock (asked) {
            asked += session;
        }
    }

    [DBus (visible = false)]
    public string calls () {
        lock (asked) {
            return string.joinv (";", asked);
        }
    }
}

public const string ADAPTER = "/org/bluez/hci0";

public class FakeBus : Object {
    public FakeObjects bluez = new FakeObjects ();
    public FakeObjects obex = new FakeObjects ();
    public FakeAdapter adapter = new FakeAdapter ();
    public FakeAgent agent = new FakeAgent ();
    public HashTable<string, FakeDevice> devices = new HashTable<string, FakeDevice> (str_hash, str_equal);
    private DBusConnection system;
    private DBusConnection session;

    private string address;
    private MainContext context = new MainContext ();
    private AsyncQueue<bool> ready = new AsyncQueue<bool> ();

    public FakeBus (string address) {
        this.address = address;
        new Thread<void> ("fakes", serve);
        ready.pop ();
    }

    private DBusConnection own (string[] names) throws Error {
        var connection = new DBusConnection.for_address_sync (
            address, DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
        );
        foreach (unowned var name in names) {
            connection.call_sync (
                "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                new Variant ("(su)", name, 0), null, DBusCallFlags.NONE, -1
            );
        }
        return connection;
    }

    private void serve () {
        context.push_thread_default ();
        try {
            // Each service on a connection of its own, as both serve an object manager at "/"
            system = own ({});
            system.register_object ("/", bluez);
            system.register_object (ADAPTER, adapter);
            add_adapter ();
            add_device (system, "speaker", "AA:00", "Speaker", "audio-card", true);
            add_device (system, "mouse", "BB:00", "Mouse", "input-mouse", true);
            add_device (system, "stranger", "CC:00", "Stranger", "phone", false);
            system.call_sync (
                "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                new Variant ("(su)", "org.bluez", 0), null, DBusCallFlags.NONE, -1
            );

            session = own ({});
            session.register_object ("/", obex);
            session.register_object ("/org/bluez/obex/session0", new FakeSession ());
            session.register_object ("/org/bluez/obex/elementary", agent);
            session.register_object ("/org/freedesktop/portal/desktop", new FakePortal ());
            foreach (unowned var name in new string[] {
                "org.bluez.obex", "org.bluez.obex.Agent1", "org.freedesktop.portal.Desktop"
            }) {
                session.call_sync (
                    "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                    new Variant ("(su)", name, 0), null, DBusCallFlags.NONE, -1
                );
            }
        } catch (Error e) {
            error (e.message);
        }
        ready.push (true);
        new MainLoop (context).run ();
    }

    private void add_adapter () {
        var properties = new HashTable<string, Variant> (str_hash, str_equal);
        properties["Powered"] = adapter.powered;
        bluez.add (ADAPTER, "org.bluez.Adapter1", properties);
    }

    private void add_device (
        DBusConnection connection, string id, string mac, string name, string icon, bool paired
    ) throws Error {
        var path = ADAPTER + "/" + id;
        var device = new FakeDevice () {
            bus = this,
            path = path
        };
        connection.register_object (path, device);
        devices[id] = device;
        announce (id, mac, name, icon, paired);
    }

    public void announce (string id, string mac, string name, string icon, bool paired) {
        var properties = new HashTable<string, Variant> (str_hash, str_equal);
        properties["Address"] = mac;
        properties["Alias"] = name;
        properties["Name"] = name;
        properties["Icon"] = icon;
        properties["Modalias"] = mac;
        properties["Paired"] = paired;
        properties["Connected"] = false;
        bluez.add (ADAPTER + "/" + id, "org.bluez.Device1", properties);
    }

    public void changed (string path, string iface, string property, Variant value) {
        emit (system, path, iface, property, value);
    }

    public void transfer_changed (string path, string property, Variant value) {
        emit (session, path, "org.bluez.obex.Transfer1", property, value);
    }

    private void emit (DBusConnection connection, string path, string iface, string property, Variant value) {
        var values = new VariantBuilder (new VariantType ("a{sv}"));
        values.add ("{sv}", property, value);
        string[] invalidated = {};
        try {
            connection.emit_signal (
                null, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                new Variant ("(s@a{sv}^as)", iface, values.end (), invalidated)
            );
        } catch (Error e) {
            error (e.message);
        }
    }
}

public FakeBus fakes;
private BluetoothIndicator.Indicator indicator;
private Gtk.Widget display_widget;
public Gtk.Widget popover;

public delegate bool Condition ();

public void settle (uint ms = 100) {
    var loop = new MainLoop ();
    Timeout.add (ms, () => {
        loop.quit ();
        return Source.REMOVE;
    });
    loop.run ();
}

public void wait_for (Condition condition, string what) {
    var deadline = get_monotonic_time () + 8 * TimeSpan.SECOND;
    while (!condition ()) {
        if (get_monotonic_time () > deadline) {
            error ("Timed out waiting for %s", what);
        }
        settle (20);
    }
}

private void collect (Gtk.Widget widget, Type type, GenericArray<Gtk.Widget> into) {
    if (widget.get_type ().is_a (type)) {
        into.add (widget);
    }
    for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
        collect (child, type, into);
    }
}

public GenericArray<Gtk.Widget> all (Gtk.Widget root, Type type) {
    var found = new GenericArray<Gtk.Widget> ();
    collect (root, type, found);
    return found;
}

private bool has_label (Gtk.Widget root, string text) {
    foreach (var widget in all (root, typeof (Gtk.Label))) {
        if (((Gtk.Label) widget).label == text) {
            return true;
        }
    }
    return false;
}

private Gtk.ListBox list () {
    return (Gtk.ListBox) all (popover, typeof (Gtk.ListBox))[0];
}

public BluetoothIndicator.Widgets.Device? row (string name) {
    for (var i = 0; list ().get_row_at_index (i) != null; i++) {
        var found = (BluetoothIndicator.Widgets.Device) list ().get_row_at_index (i);
        if (found.device.alias == name) {
            return found;
        }
    }
    return null;
}

private string row_names () {
    string[] names = {};
    for (var i = 0; list ().get_row_at_index (i) != null; i++) {
        names += ((BluetoothIndicator.Widgets.Device) list ().get_row_at_index (i)).device.alias;
    }
    return string.joinv (",", names);
}

private string tooltip () {
    return ((Gtk.Widget) display_widget).tooltip_markup ?? "";
}

private bool switch_is_on () {
    return ((Granite.SwitchModelButton) all (popover, typeof (Granite.SwitchModelButton))[0]).active;
}

private void the_adapter_is_powered_as_set () {
    assert_true (indicator.visible);
    // The setting says on, and the adapter was off
    wait_for (() => fakes.adapter.powered, "the adapter to be powered");
    fakes.changed (ADAPTER, "org.bluez.Adapter1", "Powered", new Variant.boolean (true));
    wait_for (() => tooltip ().has_prefix ("Bluetooth is on"), "the on state");
    assert_true (tooltip ().contains ("Middle-click to turn Bluetooth off"));
    assert_true (switch_is_on ());
}

private void paired_devices_are_listed () {
    assert_cmpstr (row_names (), CompareOperator.EQ, "Mouse,Speaker");
    assert_true (has_label (row ("Mouse"), "Not Connected"));
    assert_true (((Gtk.Revealer) all (popover, typeof (Gtk.Revealer))[0]).reveal_child);
}

private void activating_a_row_connects_and_disconnects () {
    list ().row_activated (row ("Speaker"));
    wait_for (() => has_label (row ("Speaker"), "Connected"), "the connection");
    wait_for (() => tooltip ().has_prefix ("Bluetooth connected"), "the connected state");

    list ().row_activated (row ("Speaker"));
    wait_for (() => has_label (row ("Speaker"), "Not Connected"), "the disconnection");
    wait_for (() => tooltip ().has_prefix ("Bluetooth is on"), "the on state again");

    fakes.devices["mouse"].fail = true;
    Test.expect_message ("org.orbylis.panel.bluetooth", LogLevelFlags.LEVEL_CRITICAL, "*Page timeout*");
    list ().row_activated (row ("Mouse"));
    wait_for (() => has_label (row ("Mouse"), "Unable to Connect"), "the failure");
    Test.assert_expected_messages ();
    fakes.devices["mouse"].fail = false;
}

private void a_transfer_shows_its_progress () {
    var path = "/org/bluez/obex/session0/transfer0";
    var properties = new HashTable<string, Variant> (str_hash, str_equal);
    properties["Status"] = "queued";
    properties["Session"] = new ObjectPath ("/org/bluez/obex/session0");
    properties["Name"] = "photo.jpg";
    properties["Filename"] = "/home/someone/.cache/obexd/photo.jpg";
    properties["Size"] = (uint64) 2000000;
    properties["Transferred"] = (uint64) 0;
    fakes.obex.add (path, "org.bluez.obex.Transfer1", properties);
    settle (300);

    var speaker = row ("Speaker");
    var progress = (Gtk.Revealer) all (speaker, typeof (Gtk.Revealer))[0];
    assert_false (progress.reveal_child);

    fakes.transfer_changed (path, "Transferred", new Variant.uint64 (1000000));
    fakes.transfer_changed (path, "Status", new Variant.string ("active"));
    wait_for (() => progress.reveal_child, "the progress");
    var bar = (Gtk.ProgressBar) all (speaker, typeof (Gtk.ProgressBar))[0];
    wait_for (() => bar.fraction == 0.5, "half way");
    assert_true (has_label (speaker, "Receiving… %s of %s".printf (format_size (1000000), format_size (2000000))));
    assert_true (has_label (speaker, "<b>Filename</b>: photo.jpg"));

    // While files are moving, the row asks obexd's agent to show the transfer, instead of connecting
    wait_for (() => progress.child_revealed, "the progress to be shown");
    list ().row_activated (speaker);
    wait_for (() => fakes.agent.calls () == "/org/bluez/obex/session0", "the agent to be asked");
    assert_true (has_label (speaker, "Not Connected"));

    fakes.transfer_changed (path, "Status", new Variant.string ("complete"));
    wait_for (() => !progress.reveal_child, "the progress to go");
    fakes.obex.remove (path, "org.bluez.obex.Transfer1");
    settle (200);
}

private void devices_come_and_go () {
    fakes.announce ("keyboard", "DD:00", "Keyboard", "input-keyboard", true);
    wait_for (() => row ("Keyboard") != null, "the new device");
    assert_cmpstr (row_names (), CompareOperator.EQ, "Keyboard,Mouse,Speaker");

    fakes.changed (ADAPTER + "/keyboard", "org.bluez.Device1", "Paired", new Variant.boolean (false));
    wait_for (() => row ("Keyboard") == null, "the forgotten device to go");

    fakes.bluez.remove (ADAPTER + "/mouse", "org.bluez.Device1");
    wait_for (() => row_names () == "Speaker", "the removed device to go");
}

private void power_off_is_shown_and_kept () {
    fakes.changed (ADAPTER, "org.bluez.Adapter1", "Powered", new Variant.boolean (false));
    wait_for (() => tooltip ().has_prefix ("Bluetooth is off"), "the off state");
    assert_true (tooltip ().contains ("Middle-click to turn Bluetooth on"));
    assert_false (switch_is_on ());
    assert_false (((Gtk.Revealer) all (popover, typeof (Gtk.Revealer))[0]).reveal_child);
    assert_false (new Settings ("org.orbylis.desktop.bluetooth").get_boolean ("enabled"));
}

private void without_an_adapter_the_indicator_hides () {
    fakes.bluez.remove (ADAPTER, "org.bluez.Adapter1");
    wait_for (() => !indicator.visible, "the indicator to hide");
}

public static int main (string[] args) {
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }

    // Starting the bus unsets DISPLAY, which GTK still needs to reach Xvfb
    var display = Environment.get_variable ("DISPLAY");
    var bus = new TestDBus (TestDBusFlags.NONE);
    bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }
    // BlueZ is a fake on the same private bus
    Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);

    if (!Gtk.init_check ()) {
        return 77;
    }

    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);

    // Kept, so that neither takes the test down when the private bus goes at the end
    DBusConnection session, system;
    try {
        session = Bus.get_sync (BusType.SESSION);
        system = Bus.get_sync (BusType.SYSTEM);
    } catch (IOError e) {
        error (e.message);
    }
    session.exit_on_close = false;
    system.exit_on_close = false;

    fakes = new FakeBus (bus.get_bus_address ());
    Granite.init ();

    indicator = new BluetoothIndicator.Indicator (true);
    wait_for (() => indicator.visible, "the adapter");
    display_widget = indicator.get_display_widget ();
    popover = indicator.get_widget ();
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    box.append (display_widget);
    box.append (popover);
    var window = new Gtk.Window () {
        child = box
    };
    window.present ();

    // One indicator, changed as it goes, so these run in this order
    Test.add_func ("/bluetooth/power", the_adapter_is_powered_as_set);
    Test.add_func ("/bluetooth/devices", paired_devices_are_listed);
    Test.add_func ("/bluetooth/connect", activating_a_row_connects_and_disconnects);
    Test.add_func ("/bluetooth/transfer", a_transfer_shows_its_progress);
    Test.add_func ("/bluetooth/changes", devices_come_and_go);
    add_speed_tests ();
    Test.add_func ("/bluetooth/off", power_off_is_shown_and_kept);
    Test.add_func ("/bluetooth/no-adapter", without_an_adapter_the_indicator_hides);

    // Leaving at once: GTestDBus stops its daemon when this process is gone
    Process.exit (Test.run ());
}
