// Gibt types/scriptable.d.ts bzw. types/jsconfig.json aus (tools/build-types.sh).
import { buildDts, JSCONFIG } from '../editor/src/dts.js';
print((globalThis.arguments && arguments[0] === 'jsconfig' ? JSCONFIG : buildDts()).replace(/\n$/, ''));
