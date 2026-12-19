// Einstieg für tools/test.sh – lädt alle Testdateien und führt sie aus.
import { run } from './harness.js';
import './spec.test.js';
import './encoding.test.js';
import './messages.test.js';
import './menubar.test.js';
import './bridge.test.js';
import './runtime.test.js';
import './modules.test.js';
import './scripts.test.js';
import './api-basic.test.js';
import './api-host.test.js';
import './api-ui.test.js';
import './api-widget.test.js';
import './api-system.test.js';
import './api-personal.test.js';
import './api-ai.test.js';
import './api-aitools.test.js';
import './api-mcpclient.test.js';
import '../../editor/tests/complete.test.js';

await run();
