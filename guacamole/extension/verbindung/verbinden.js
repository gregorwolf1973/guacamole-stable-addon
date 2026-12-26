/*
 * Jede Verbindung nur einmal aufbauen (Guacamole Stable Add-on).
 *
 * Guacamole ruft ManagedClient.connect() bei jeder Groessenaenderung der
 * Anzeige auf, auf Tablets also bei jedem Auf- und Zuklappen der Tastatur und
 * bei Enter. Laeuft die Verbindung schon und wird trotzdem ein zweites Mal
 * verbunden, haengen zwei WebSockets am selben Tunnel, beide verstummen, und
 * guacd trennt nach 15 s mit "User is not responding".
 */
(function () {
    'use strict';
    angular.module('client').config(['$provide', function ($provide) {
        $provide.decorator('ManagedClient', ['$delegate', function ($delegate) {
            var verbunden = new WeakSet();
            var connect = $delegate.connect;
            $delegate.connect = function (managedClient) {
                if (managedClient.clientState.connectionState === 'IDLE') {
                    if (verbunden.has(managedClient)) {
                        console.warn('Guacamole Stable: zweiter Verbindungsaufbau verhindert');
                        return;
                    }
                    verbunden.add(managedClient);
                }
                return connect.apply(this, arguments);
            };
            return $delegate;
        }]);
    }]);
})();
