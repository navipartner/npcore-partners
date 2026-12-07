(function () {
    "use strict";
    var host = document.getElementById('controlAddIn');
    host.innerHTML = '<div id="npr-membership-timeline"></div>';
    window.NPRMembershipTimeline.mount('#npr-membership-timeline');
    Microsoft.Dynamics.NAV.InvokeExtensibilityMethod('OnControlReady', []);
})();
