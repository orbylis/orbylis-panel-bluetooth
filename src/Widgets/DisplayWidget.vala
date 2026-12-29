/*
* SPDX-License-Identifier: LGPL-2.1-or-later
* SPDX-FileCopyrightText: 2015-2025 elementary, Inc. (https://elementary.io)
*/

public class BluetoothIndicator.Widgets.DisplayWidget : Granite.Bin {
    public BluetoothIndicator.Services.ObjectManager object_manager { get; construct; }

    private BluetoothIndicator.Symbol symbol;

    public DisplayWidget (BluetoothIndicator.Services.ObjectManager object_manager) {
        Object (object_manager: object_manager);
    }

    construct {
        symbol = new BluetoothIndicator.Symbol ("/org/orbylis/wingpanel/bluetooth/icons/bluetooth.svg") {
            pixel_size = 24
        };

        child = symbol;

        // Methods rather than lambdas, which would keep the widget alive for as long as the manager
        object_manager.global_state_changed.connect (set_icon);
        object_manager.notify["retrieve-finished"].connect (set_icon);
        // Whatever changes before it is shown is taken up then
        realize.connect_after (on_realize);
        set_icon ();

        var gesture_click = new Gtk.GestureClick () {
            button = Gdk.BUTTON_MIDDLE
        };
        gesture_click.pressed.connect (toggle_enabled);

        add_controller (gesture_click);
    }

    private void toggle_enabled () {
        object_manager.settings.set_boolean (
            "enabled",
            !object_manager.settings.get_boolean ("enabled")
        );
    }

    private void set_icon () {
        if (get_realized ()) {
            update_icon ();
        }
    }

    private void on_realize () {
        if (object_manager.retrieve_finished) {
            update_icon ();
        }
    }

    private void update_icon () {
        var state = object_manager.is_powered;
        var connected = object_manager.is_connected;
        string description;
        string context;

        if (state) {
            context = _("Middle-click to turn Bluetooth off");
            if (connected) {
                symbol.state = BluetoothIndicator.SymbolState.ACTIVE;
                description = _("Bluetooth connected");
            } else {
                symbol.state = BluetoothIndicator.SymbolState.NORMAL;
                description = _("Bluetooth is on");
            }
        } else {
            symbol.state = BluetoothIndicator.SymbolState.DISABLED;
            description = _("Bluetooth is off");
            context = _("Middle-click to turn Bluetooth on");
        }

        tooltip_markup = "%s\n%s".printf (
            description, Granite.TOOLTIP_SECONDARY_TEXT_MARKUP.printf (context)
        );
    }
}
