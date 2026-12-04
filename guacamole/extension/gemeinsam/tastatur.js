/*
 * Tastatur standardmaessig an, aber eingeklappt (Guacamole Stable Add-on).
 *
 * 1. Die Eingabemethode wird einmal je Browser auf die Vorgabe aus modus.js
 *    gestellt ("text" = Tablet-/Handytastatur ueber Guacamoles Texteingabe,
 *    "osk" = Guacamole-Bildschirmtastatur). Waehlt man danach im Menue
 *    (Strg+Alt+Shift) oder in den Einstellungen etwas anderes, bleibt diese
 *    Wahl erhalten - bis sich die Vorgabe des Add-ons aendert.
 * 2. Die Tastatur startet eingeklappt; ein runder Knopf rechts unten klappt
 *    sie auf und zu. Bei der Texteingabe oeffnet der Knopf zugleich die
 *    Tastatur des Geraets.
 *
 * Dieses Skript laeuft vor dem Start von AngularJS, deshalb wirkt die
 * Aenderung in localStorage schon beim ersten Laden.
 */
(function () {
    'use strict';

    var MODE = window.GUAC_STABLE_KBD_MODE === 'osk' ? 'osk' : 'text';

    var PREFS_KEY = 'GUAC_PREFERENCES';
    var MARKER_KEY = 'GUAC_STABLE_OSK_DEFAULT';
    var BUTTON_ID = 'guac-stable-osk-toggle';
    var OPEN_CLASS = 'guac-stable-kbd-open';

    // --- 1. Vorgabe setzen (einmal je Browser und je Vorgabe) -------------
    try {
        if (window.localStorage && localStorage.getItem(MARKER_KEY) !== MODE) {
            var prefs = null;
            try {
                prefs = JSON.parse(localStorage.getItem(PREFS_KEY));
            }
            catch (ignore) {
                prefs = null;
            }
            if (!prefs || typeof prefs !== 'object')
                prefs = {};
            prefs.inputMethod = MODE;
            localStorage.setItem(PREFS_KEY, JSON.stringify(prefs));
            localStorage.setItem(MARKER_KEY, MODE);
        }
    }
    catch (ignore) {
        // Kein localStorage (z. B. gesperrt) - Guacamole-Vorgabe bleibt
    }

    // --- 2. Ein-/Ausklappen -----------------------------------------------
    var open = false;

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

    // Sichtbare Eingabe: Texteingabe-Leiste oder Bildschirmtastatur
    function findContainer() {
        return document.querySelector('.client-view .text-input-container')
            || document.querySelector('.client-view .keyboard-container');
    }

    function textTarget(container) {
        return container.querySelector('textarea.target');
    }

    function onButton(e) {
        e.preventDefault();
        e.stopPropagation();

        var container = findContainer();
        if (!container)
            return;
        var target = textTarget(container);

        if (target) {
            // Texteingabe: offen, aber Geraetetastatur zu (z. B. mit der
            // Zurueck-Taste geschlossen) -> nur wieder oeffnen
            if (open && document.activeElement !== target) {
                target.focus();
            }
            else {
                open = !open;
                update();
                // focus() muss direkt in der Beruehrung passieren, sonst
                // oeffnen Android/iOS die Tastatur nicht
                if (open)
                    target.focus();
                else
                    target.blur();
            }
        }
        else {
            open = !open;
            update();
        }

        e.currentTarget.blur();
    }

    function createButton() {
        var button = document.createElement('button');
        button.id = BUTTON_ID;
        button.type = 'button';
        button.innerHTML = ICON;

        // Kein Fokus auf dem Knopf: sonst landen Leertaste/Enter dort und
        // das Textfeld verliert den Fokus (Geraetetastatur ginge zu)
        button.addEventListener('mousedown', function (e) {
            e.preventDefault();
        });
        button.addEventListener('click', onButton);

        return button;
    }

    function update() {
        var container = findContainer();
        var button = document.getElementById(BUTTON_ID);

        // Keine Tastatur gewaehlt: Knopf entfernen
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

        if (container.classList.contains(OPEN_CLASS) !== open)
            container.classList.toggle(OPEN_CLASS, open);

        var label = open ? 'Tastatur ausblenden' : 'Tastatur einblenden';
        if (button.title !== label) {
            button.title = label;
            button.setAttribute('aria-label', label);
            button.setAttribute('aria-expanded', open ? 'true' : 'false');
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
