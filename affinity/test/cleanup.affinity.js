// Closes, without saving, the test documents whose session IDs are listed in
// CLOSE (prepend e.g. `const CLOSE = ['…', '…'];`). It only ever closes
// documents it's explicitly given, so it can't touch anything of yours.
const { Document } = require('/document.js');
const ids = typeof CLOSE !== 'undefined' ? CLOSE : [];
const closed = [];
for (const doc of [...Document.all]) {
    const id = doc.sessionUuid;  // read before closing: a closed document is disposed
    if (ids.includes(id) && !String(doc.path ?? '')) {
        doc.close();
        closed.push(id);
    }
}
console.log('closed:', closed.length);
console.log('still open:', [...Document.all].map(d => d.sessionUuid).join(', ') || 'none');
