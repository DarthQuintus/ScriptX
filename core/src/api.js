// Stellt die Scriptable-Klassen für einen Lauf zusammen (Phase 2: Grundbefehle, Phase 3: Fenster und Dialoge, Phase 4: Widgets, Phase 5: Anbindung).
import { Point, Size, Rect } from './geometry.js';
import { Color, setColorAppearance } from './color.js';
import { Font } from './font.js';
import { UUID } from './uuid.js';
import { XMLParser } from './xmlparser.js';
import { Data, attachDataFile } from './data.js';
import { createDateFormatterClass, createRelativeDateTimeFormatterClass } from './dateformat.js';
import { createFileManagerClass } from './filemanager.js';
import { createKeychain } from './keychain.js';
import { createRequestClass } from './request.js';
import { createDevice } from './device.js';
import { createTimerClass } from './timer.js';
import { createScriptObject, createURLScheme } from './script-api.js';
import { Image, attachImage } from './image.js';
import { createAlertClass } from './alert.js';
import { UITableRow, UITableCell, createUITableClass } from './uitable.js';
import { createWebViewClass } from './webview.js';
import { createListWidgetClass, WidgetStack, WidgetText, WidgetDate, WidgetImage, WidgetSpacer, LinearGradient } from './widget.js';
import { DrawContext, Path, SFSymbol, attachDrawing } from './drawing.js';
import { createNotificationClass } from './notification.js';
import { createCallbackURLClass } from './callbackurl.js';
import { createAIClass, createScriptXInfo } from './ai.js';
import { createAIToolsClass } from './aitools.js';
import { createMCPClientClass } from './mcpclient.js';
import { createLocation } from './location.js';
import { createCalendarClasses } from './calendar.js';
import { createContactsClasses } from './contacts.js';
import { createSpeech, createDictation } from './speech.js';
import { createQuickLook, createDocumentPicker, createShareSheet, createPasteboard, createSafari, createPhotos, createDatePickerClass, createMailClass, createMessageClass } from './dialogs.js';

/**
 * @param {{bridge: object, run: object, name: string, args: object}} ctx  bridge ist die Bridge des Laufs (run.bridge)
 */
export function createApi({ bridge, run, name, args }) {
  const Device = createDevice(bridge);
  setColorAppearance(() => Device.isUsingDarkAppearance());
  attachDataFile(bridge);
  attachImage(bridge);
  attachDrawing(bridge, () => Device.screenScale());
  // Kennungen für Tabellen und WebViews, eindeutig je Lauf
  let seq = 0;
  const nextId = (prefix) => `${prefix}${++seq}`;
  const WebView = createWebViewClass(bridge, nextId);
  const Alert = createAlertClass(bridge);
  const DatePicker = createDatePickerClass(bridge);
  return {
    Point, Size, Rect, Color, Font, UUID, XMLParser, Data, Device,
    DateFormatter: createDateFormatterClass(Device.locale),
    RelativeDateTimeFormatter: createRelativeDateTimeFormatterClass(Device.locale),
    FileManager: createFileManagerClass(bridge),
    Keychain: createKeychain(bridge),
    Request: createRequestClass(bridge),
    Timer: createTimerClass(bridge, run),
    Script: createScriptObject(run, name),
    URLScheme: createURLScheme(name, args && args.queryParameters),
    Image,
    Alert,
    UITable: createUITableClass(bridge, nextId),
    UITableRow,
    UITableCell,
    WebView,
    QuickLook: createQuickLook(bridge),
    DocumentPicker: createDocumentPicker(bridge),
    ShareSheet: createShareSheet(bridge),
    Pasteboard: createPasteboard(bridge),
    Safari: createSafari(bridge, WebView),
    Photos: createPhotos(bridge),
    DatePicker,
    Mail: createMailClass(bridge),
    Message: createMessageClass(bridge),
    ListWidget: createListWidgetClass(bridge),
    WidgetStack, WidgetText, WidgetDate, WidgetImage, WidgetSpacer, LinearGradient,
    DrawContext, Path, SFSymbol,
    Notification: createNotificationClass(bridge, name, args && args.notification),
    CallbackURL: createCallbackURLClass(bridge),
    Location: createLocation(bridge),
    ...createCalendarClasses(bridge, { Alert, DatePicker }),
    ...createContactsClasses(bridge),
    Speech: createSpeech(bridge),
    Dictation: createDictation(bridge),
    // nur in ScriptX
    AI: createAIClass(bridge, nextId),
    AITools: createAIToolsClass(bridge, nextId, name),
    MCPClient: createMCPClientClass(bridge, nextId),
    ScriptX: createScriptXInfo(bridge, run),
  };
}
