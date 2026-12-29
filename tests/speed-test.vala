// Nothing the Bluetooth indicator does waits for BlueZ or obexd: the fakes answer slowly here

private const int DELAY_MS = 300;

private delegate void Action ();

private int64 stalled (uint ms, Action action) {
    var stall = new Speed.Stall ();
    settle (20);
    action ();
    return stall.finish (ms);
}

private void quick_again () {
    AtomicInt.set (ref Slow.ms, 0);
    settle (DELAY_MS * 3);
}

private Settings bluetooth_settings () {
    return new Settings ("org.orbylis.desktop.bluetooth");
}

private BluetoothIndicator.Services.ObjectManager ready_manager () {
    var manager = new BluetoothIndicator.Services.ObjectManager ();
    wait_for (() => manager.retrieve_finished, "the adapters");
    return manager;
}

private void set_adapter (bool powered) {
    fakes.adapter.powered = powered;
    fakes.changed (ADAPTER, "org.bluez.Adapter1", "Powered", new Variant.boolean (powered));
}

private void apply_setting (BluetoothIndicator.Services.ObjectManager manager, bool enabled) {
    bluetooth_settings ().set_boolean ("enabled", enabled);
    manager.set_state_from_settings.begin ();
}

private void powering_the_adapter_does_not_wait () {
    var manager = ready_manager ();
    set_adapter (false);
    wait_for (() => !manager.get_global_state (), "the adapter off");
    var writes = AtomicInt.get (ref fakes.adapter.writes);
    AtomicInt.set (ref Slow.ms, DELAY_MS);
    var gap = stalled (50, () => apply_setting (manager, true));
    assert_true (gap < Speed.Stall.LIMIT_MS);
    wait_for (() => AtomicInt.get (ref fakes.adapter.writes) == writes + 1, "the write");
    assert_true (fakes.adapter.powered);
    quick_again ();
}

private void an_adapter_already_as_set_is_left_alone () {
    var manager = ready_manager ();
    set_adapter (true);
    wait_for (() => manager.get_global_state (), "the adapter on");
    var writes = AtomicInt.get (ref fakes.adapter.writes);
    apply_setting (manager, true);
    settle (200);
    assert_cmpint (AtomicInt.get (ref fakes.adapter.writes), CompareOperator.EQ, writes);
}

// Changed back before the first write is answered: the last wish holds
private void the_last_power_setting_wins () {
    var manager = ready_manager ();
    set_adapter (false);
    wait_for (() => !manager.get_global_state (), "the adapter off");
    var writes = AtomicInt.get (ref fakes.adapter.writes);
    AtomicInt.set (ref Slow.ms, DELAY_MS);
    apply_setting (manager, true);
    apply_setting (manager, false);
    wait_for (() => AtomicInt.get (ref fakes.adapter.writes) == writes + 2, "both writes");
    assert_false (fakes.adapter.powered);
    quick_again ();
    bluetooth_settings ().set_boolean ("enabled", true);
    set_adapter (true);
    settle ();
}

private void a_popover_built_before_bluez_answers () {
    var manager = new BluetoothIndicator.Services.ObjectManager ();
    var early = new BluetoothIndicator.Widgets.PopoverWidget (
        manager, new BluetoothIndicator.Services.ObexManager (), true
    );
    wait_for (() => all (early, typeof (BluetoothIndicator.Widgets.Device)).length > 0, "the devices");
}

private int gets = 0;

private void missing_properties_are_not_asked_for () {
    DBusConnection connection;
    try {
        connection = Bus.get_sync (BusType.SYSTEM);
    } catch (IOError e) {
        error (e.message);
    }
    var filter = connection.add_filter ((c, message, incoming) => {
        if (!incoming && message.get_member () == "Get") {
            AtomicInt.inc (ref gets);
        }
        return message;
    });
    // As BlueZ lists a device that has told it no name or kind
    var properties = new HashTable<string, Variant> (str_hash, str_equal);
    properties["Address"] = "EE:00";
    properties["Paired"] = true;
    fakes.bluez.add (ADAPTER + "/nameless", "org.bluez.Device1", properties);
    var list = (Gtk.ListBox) all (popover, typeof (Gtk.ListBox))[0];
    var rows = 0;
    while (list.get_row_at_index (rows) != null) {
        rows++;
    }
    wait_for (() => list.get_row_at_index (rows) != null, "the nameless device");
    settle ();
    list.invalidate_sort ();
    connection.remove_filter (filter);
    assert_cmpint (AtomicInt.get (ref gets), CompareOperator.EQ, 0);

    var count = rows + 1;
    fakes.bluez.remove (ADAPTER + "/nameless", "org.bluez.Device1");
    wait_for (() => list.get_row_at_index (count - 1) == null, "it to go");
}

private void add_transfer (string path) {
    var properties = new HashTable<string, Variant> (str_hash, str_equal);
    properties["Status"] = "queued";
    properties["Session"] = new ObjectPath ("/org/bluez/obex/session0");
    properties["Size"] = (uint64) 2000000;
    properties["Transferred"] = (uint64) 0;
    fakes.obex.add (path, "org.bluez.obex.Transfer1", properties);
}

private void a_new_transfer_does_not_wait () {
    var path = "/org/bluez/obex/session0/transfer1";
    AtomicInt.set (ref Slow.ms, DELAY_MS);
    var gap = stalled (100, () => add_transfer (path));
    assert_true (gap < Speed.Stall.LIMIT_MS);
    // It moves before its session has answered
    fakes.transfer_changed (path, "Transferred", new Variant.uint64 (1000000));
    fakes.transfer_changed (path, "Status", new Variant.string ("active"));
    var progress = (Gtk.Revealer) all (row ("Speaker"), typeof (Gtk.Revealer))[0];
    wait_for (() => progress.reveal_child, "the progress");
    quick_again ();
    fakes.transfer_changed (path, "Status", new Variant.string ("complete"));
    wait_for (() => !progress.reveal_child, "the progress to go");
    fakes.obex.remove (path, "org.bluez.obex.Transfer1");
    settle ();
}

private void a_transfer_gone_at_once_is_not_listed () {
    var obex = new BluetoothIndicator.Services.ObexManager ();
    var added = 0;
    obex.transfer_added.connect (() => added++);
    // The manager has to be listening first
    settle (300);
    var path = "/org/bluez/obex/session0/transfer2";
    AtomicInt.set (ref Slow.ms, DELAY_MS);
    add_transfer (path);
    fakes.obex.remove (path, "org.bluez.obex.Transfer1");
    settle (DELAY_MS * 3);
    assert_cmpint (added, CompareOperator.EQ, 0);
    assert_cmpuint (obex.active_transfers.length, CompareOperator.EQ, 0);
    quick_again ();
}

private void the_panel_icon_waits_to_be_shown_once () {
    var widget = new BluetoothIndicator.Widgets.DisplayWidget (ready_manager ());
    for (var i = 0; i < 3; i++) {
        widget.object_manager.global_state_changed (true, false);
    }
    var handlers = SignalHandler.block_matched (
        widget, SignalMatchType.ID, Signal.lookup ("realize", typeof (Gtk.Widget)), 0, null, null, null
    );
    assert_cmpuint (handlers, CompareOperator.LE, 1);

    var weak_widget = WeakRef (widget);
    widget = null;
    assert_null (weak_widget.get ());
}

private void a_removed_row_is_freed () {
    fakes.announce ("pen", "FF:00", "Pen", "input-tablet", true);
    wait_for (() => row ("Pen") != null, "the new device");
    var weak_row = WeakRef (row ("Pen"));
    fakes.bluez.remove (ADAPTER + "/pen", "org.bluez.Device1");
    wait_for (() => row ("Pen") == null, "it to go");
    settle ();
    assert_null (weak_row.get ());
}

public void add_speed_tests () {
    Test.add_func ("/bluetooth/speed-power", powering_the_adapter_does_not_wait);
    Test.add_func ("/bluetooth/speed-unchanged", an_adapter_already_as_set_is_left_alone);
    Test.add_func ("/bluetooth/speed-superseded", the_last_power_setting_wins);
    Test.add_func ("/bluetooth/speed-early-popover", a_popover_built_before_bluez_answers);
    Test.add_func ("/bluetooth/speed-missing-properties", missing_properties_are_not_asked_for);
    Test.add_func ("/bluetooth/speed-transfer", a_new_transfer_does_not_wait);
    Test.add_func ("/bluetooth/speed-transfer-gone", a_transfer_gone_at_once_is_not_listed);
    Test.add_func ("/bluetooth/speed-realize", the_panel_icon_waits_to_be_shown_once);
    Test.add_func ("/bluetooth/speed-removed-row", a_removed_row_is_freed);
}
