/*
 * Bildschirmtastatur standardmaessig an, aber eingeklappt
 * (Guacamole Stable Add-on).
 *
 * 1. Einmal je Browser wird die Eingabemethode auf "Bildschirmtastatur"
 *    gestellt. Waehlt man danach im Menue (Strg+Alt+Shift) oder in den
 *    Einstellungen etwas anderes, bleibt diese Wahl erhalten.
 * 2. Die Tastatur startet eingeklappt; ein runder Knopf rechts unten
 *    klappt sie auf und zu.
 *
 * Dieses Skript laeuft vor dem Start von AngularJS, deshalb wirkt die
 * Aenderung in localStorage schon beim ersten Laden.
 */
(function () {
    'use strict';

    var PREFS_KEY = 'GUAC_PREFERENCES';
    var MARKER_KEY = 'GUAC_STABLE_OSK_DEFAULT';
    var BUTTON_ID = 'guac-stable-osk-toggle';
    var COLLAPSED_CLASS = 'guac-stable-osk-collapsed';

    // --- 1. Vorgabe einmalig setzen ----------------------------------------
    try {
        if (window.localStorage && !localStorage.getItem(MARKER_KEY)) {
            var prefs = null;
            try {
                prefs = JSON.parse(localStorage.getItem(PREFS_KEY));
            }
            catch (ignore) {
                prefs = null;
            }
            if (!prefs || typeof prefs !== 'object')
                prefs = {};
            prefs.inputMethod = 'osk';
            localStorage.setItem(PREFS_KEY, JSON.stringify(prefs));
            localStorage.setItem(MARKER_KEY, '1');
        }
    }
    catch (ignore) {
        // Kein localStorage (z. B. gesperrt) - Guacamole-Vorgabe bleibt
    }

    // --- 2. Ein-/Ausklappen -----------------------------------------------
    var collapsed = true;

    var ICON = '<svg viewBox="0 0 24 24" aria-hidden="true">'
        + '<rect x="1.5" y="5" width="21" height="14" rx="2" fill="none" '
        + 'stroke="currentColor" stroke-width="1.6"/>'
        + '<g fill="currentColor">'
        + '<rect x="4" y="8" width="2" height="2"/><rect x="7.5" y="8" width="2" height="2"/>'
        + '<rect x="11" y="8" width="2" height="2"/><rect x="14.5" y="8" width="2" height="2"/>'
        + '<rect x="18" y="8" width="2" height="2"/>'
        + '<rect x="5.5" y="11.5" width="2" height="2"/><rect x="9" y="11.5" width="2" height="2"/>'
        + '<rect x="12.5" y="11.5" width="2" height="2"/><rect x="16" y="11.5" width="2" height="2"/>'
        + '<rect x="7" y="15" width="10" height="1.8"/>'
        + '</g></svg>';

    function createButton() {
        var button = document.createElement('button');
        button.id = BUTTON_ID;
        button.type = 'button';
        button.innerHTML = ICON;

        // Kein Fokus auf dem Knopf, sonst landen Leertaste/Enter dort
        button.addEventListener('mousedown', function (e) {
            e.preventDefault();
        });

        button.addEventListener('click', function (e) {
            e.preventDefault();
            e.stopPropagation();
            collapsed = !collapsed;
            button.blur();
            update();
        });

        return button;
    }

    function update() {
        var container = document.querySelector('.client-view .keyboard-container');
        var button = document.getElementById(BUTTON_ID);

        // Keine Bildschirmtastatur sichtbar: Knopf entfernen
        if (!container) {
            if (button && button.parentNode)
                button.parentNode.removeChild(button);
            return;
        }

        var bottom = container.parentNode;
        if (!button)
            button = createButton();
        if (button.parentNode !== bottom)
            bottom.appendChild(button);

        if (container.classList.contains(COLLAPSED_CLASS) !== collapsed)
            container.classList.toggle(COLLAPSED_CLASS, collapsed);

        var label = collapsed ? 'Tastatur einblenden' : 'Tastatur ausblenden';
        if (button.title !== label) {
            button.title = label;
            button.setAttribute('aria-label', label);
            button.setAttribute('aria-expanded', collapsed ? 'false' : 'true');
        }
    }

    // DOM-Aenderungen gebuendelt einmal je Bild auswerten
    var pending = false;
    function schedule() {
        if (pending)
            return;
        pending = true;
        window.requestAnimationFrame(function () {
            pending = false;
            update();
        });
    }

    function start() {
        new MutationObserver(schedule).observe(document.body, {
            childList: true,
            subtree: true
        });
        schedule();
    }

    if (document.body)
        start();
    else
        document.addEventListener('DOMContentLoaded', start);

})();
