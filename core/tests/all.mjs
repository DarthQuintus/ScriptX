// Einstieg für tools/test.sh – lädt alle Testdateien und führt sie aus.
import { run } from './harness.js';
import './spec.test.js';
import './encoding.test.js';
import './bridge.test.js';
import './runtime.test.js';
import './modules.test.js';
import './scripts.test.js';

await run();
