// OKLCH Live: the helper script for the OKLCH Panel app. It keeps running in
// Affinity and, every 40 ms, asks the panel (a tiny server on 127.0.0.1)
// whether the colour changed:
//   - a new colour is shown as a live preview on the selection;
//   - when the panel says the gesture ended ("commit"), it's applied for
//     real, as one undo step;
//   - when the selection (or its colour) changes, its colour is sent back
//     to the panel so the picker follows what you select.
// It stops when the panel quits or can't be reached for a few seconds.
//
// Protocol (all GET, answered with JSON):
//   /hello?doc=…&profile=…            once at start
//   /poll?seq=N   → {seq} if nothing new since N, else
//                   {seq, color:{l,c,h}, alpha, target, commit} or {quit:true}
//   /selection?has=1&l=&c=&h=&a=&n=&doc=   or  /selection?has=0

const { setInterval } = require('/timers.js');
const { HttpRequest, RequestMethod } = require('/network.js');
const { Document } = require('/document.js');

function startLive() {
    const core = OKLCHCore;
    const af = OKLCHAffinity;
    const port = typeof OKLCH_LIVE_PORT !== 'undefined' ? OKLCH_LIVE_PORT : 6768;
    const base = `http://127.0.0.1:${port}`;

    let seq = -1;            // last panel state handled
    let inFlight = false;    // one request at a time
    let previewDoc = null;   // document holding uncommitted previews
    let previewNodes = null; // the objects being previewed
    let lastSelectionKey = '';
    let failures = 0;
    let ticks = 0;
    let stopped = false;

    const get = (path, callback) => {
        const request = HttpRequest.create(base + path, RequestMethod.Get);
        request.setTimeoutInSec(2);
        request.doAsync((err, result) => {
            const response = result?.response;
            callback(err || !response || !response.isSuccess ? null : String(response.content));
        });
    };
    const q = (params) => Object.entries(params).map(([k, v]) => `${k}=${encodeURIComponent(v)}`).join('&');

    function stop(reason) {
        if (stopped) return;
        stopped = true;
        timer.cancel();
        if (previewDoc) { try { previewDoc.clearPreviews(); } catch (e) { /* closed */ } }
        console.log(`OKLCH Live stopped: ${reason}`);
    }

    function currentSelection() {
        const doc = Document.current;
        if (!doc) return { doc: null, nodes: [] };
        return { doc, nodes: [...doc.selection.nodes] };
    }

    function apply(msg) {
        const { doc, nodes } = currentSelection();
        if (!doc || nodes.length == 0) return;
        // Previews belong to one gesture on one selection; start over if it changed.
        if (previewDoc && (previewDoc !== doc || previewNodes.length !== nodes.length)) {
            try { previewDoc.clearPreviews(); } catch (e) { /* closed */ }
            previewDoc = null;
        }
        const colour = af.colourFor(doc, msg.color, msg.alpha ?? 1);
        const cmd = af.applyCommand(doc, nodes, [colour], msg.target || 'fill');
        if (!cmd) return;
        if (msg.commit) {
            doc.clearPreviews();
            doc.executeCommand(cmd, false);
            previewDoc = null;
            previewNodes = null;
            lastSelectionKey = selectionKey(doc, nodes);  // our own change: don't echo it back
        } else {
            doc.executeCommand(cmd, true);
            previewDoc = doc;
            previewNodes = nodes;
        }
    }

    function selectionKey(doc, nodes) {
        if (!doc || nodes.length == 0) return 'none';
        const found = af.selectionColour(doc, nodes, 'fill', 0);
        const colour = found ? core.css(found.color, found.alpha) : 'no colour';
        return `${doc.sessionUuid}|${nodes.length}|${colour}`;
    }

    function watchSelection() {
        if (previewDoc) return;  // mid-gesture: the panel is the source of truth
        const { doc, nodes } = currentSelection();
        const key = selectionKey(doc, nodes);
        if (key === lastSelectionKey) return;
        lastSelectionKey = key;
        const found = doc && nodes.length ? af.selectionColour(doc, nodes, 'fill', 0) : null;
        const params = found
            ? { has: 1, l: found.color.l, c: found.color.c, h: found.color.h, a: found.alpha, n: nodes.length, doc: doc.sessionUuid }
            : { has: 0, n: nodes.length };
        get(`/selection?${q(params)}`, () => {});
    }

    const timer = setInterval(40, () => {
        if (stopped || inFlight) return;
        inFlight = true;
        get(`/poll?seq=${seq}`, (body) => {
            inFlight = false;
            if (body == null) {
                if (++failures > 125) stop('the panel could not be reached for 5 seconds');
                return;
            }
            failures = 0;
            let msg;
            try { msg = JSON.parse(body); } catch (e) { return; }
            if (msg.quit) return stop('the panel asked it to stop');
            if (typeof msg.seq === 'number' && msg.seq !== seq && msg.color) {
                seq = msg.seq;
                try { apply(msg); } catch (e) { console.log(`apply failed: ${e}`); }
            } else if (typeof msg.seq === 'number') {
                seq = msg.seq;
            }
            if (++ticks % 5 == 0) {
                try { watchSelection(); } catch (e) { console.log(`selection check failed: ${e}`); }
            }
        });
    });

    const { doc } = currentSelection();
    get(`/hello?${q({ doc: doc ? doc.sessionUuid : '', profile: doc ? doc.colourProfile.name : '' })}`, () => {});
    console.log(`OKLCH Live started, talking to ${base}`);
}
