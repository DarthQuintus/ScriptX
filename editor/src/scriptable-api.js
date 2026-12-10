// Die Scriptable-API für die Autovervollständigung. core/tests prüft (editor/tests/complete.test.js), dass sie zum Kern passt:
// Neue Methode im Kern → hier eintragen, sonst schlägt der Test fehl.
//
// Format, je Zeile:   class Name(Parameter)      Klasse mit new
//                     object Name                globales Objekt (nur feste Mitglieder)
//                       name: Typ                Eigenschaft
//                       name(Parameter): Typ     Methode
//                       static …                 an der Klasse statt am Objekt
// Promise<X> steht für „mit await aufrufen“. Typen mit [] sind Arrays. Kleinbuchstaben-Typen sind JavaScript-Werte.

const COLOR_NAMES = ['black', 'darkGray', 'lightGray', 'white', 'gray', 'red', 'green', 'blue', 'cyan', 'yellow', 'magenta', 'orange', 'purple', 'brown', 'clear'];
const WEIGHTS = ['ultraLight', 'thin', 'light', 'regular', 'medium', 'semibold', 'bold', 'heavy', 'black'];
const TEXT_STYLES = ['largeTitle', 'title1', 'title2', 'title3', 'headline', 'subheadline', 'body', 'callout', 'footnote', 'caption1', 'caption2'];
const lines = (list, fn) => list.map(fn).join('\n');

const TEXT_MEMBERS = `
  textColor: Color
  font: Font
  textOpacity: number
  lineLimit: number
  minimumScaleFactor: number
  shadowColor: Color
  shadowRadius: number
  shadowOffset: Point
  url: string
  leftAlignText()
  centerAlignText()
  rightAlignText()`;

const CONTAINER_MEMBERS = `
  backgroundColor: Color
  backgroundImage: Image
  backgroundGradient: LinearGradient
  spacing: number
  url: string
  addText(text): WidgetText
  addDate(date): WidgetDate
  addImage(image): WidgetImage
  addSpacer(length): WidgetSpacer
  addStack(): WidgetStack
  setPadding(top, leading, bottom, trailing)
  useDefaultPadding()`;

export const API_TEXT = `
class AI(provider)
  provider: string
  instructions: string
  model: string
  onText: function
  limits: object
  isBusy: boolean
  ask(prompt, images): Promise<string>
  cancel()
  reset()
  static providers(): Promise<object[]>

class Alert()
  title: string
  message: string
  addAction(title)
  addDestructiveAction(title)
  addCancelAction(title)
  addTextField(placeholder, text): TextField
  addSecureTextField(placeholder, text): TextField
  textFieldValue(index): string
  presentAlert(): Promise<number>
  presentSheet(): Promise<number>

class CallbackURL(baseURL)
  addParameter(name, value)
  open(): Promise<object>
  getURL(): string

class Color(hex, alpha)
  hex: string
  red: number
  green: number
  blue: number
  alpha: number
  static dynamic(lightColor, darkColor): Color
${lines(COLOR_NAMES, (n) => `  static ${n}(): Color`)}

class Data
  toRawString(): string
  toBase64String(): string
  getBytes(): number[]
  length: number
  static fromString(string): Data
  static fromFile(filePath): Data
  static fromBase64String(base64String): Data
  static fromBytes(bytes): Data
  static fromJPEG(image): Data
  static fromPNG(image): Data

class DateFormatter()
  dateFormat: string
  locale: string
  string(date): string
  date(string): Date
${lines(['No', 'Short', 'Medium', 'Long', 'Full'], (n) => `  use${n}DateStyle()\n  use${n}TimeStyle()`)}

class DatePicker()
  initialDate: Date
  minimumDate: Date
  maximumDate: Date
  countdownDuration: number
  minuteInterval: number
  pickTime(): Promise<Date>
  pickDate(): Promise<Date>
  pickDateAndTime(): Promise<Date>
  pickCountdownDuration(): Promise<number>

object Device
  name(): string
  systemName(): string
  systemVersion(): string
  model(): string
  isPhone(): boolean
  isPad(): boolean
  screenSize(): Size
  screenResolution(): Size
  screenScale(): number
  screenBrightness(): number
  setScreenBrightness(percentage)
  isInPortrait(): boolean
  isInPortraitUpsideDown(): boolean
  isInLandscapeLeft(): boolean
  isInLandscapeRight(): boolean
  isFaceUp(): boolean
  isFaceDown(): boolean
  batteryLevel(): number
  isDischarging(): boolean
  isCharging(): boolean
  isFullyCharged(): boolean
  preferredLanguages(): string[]
  locale(): string
  language(): string
  isUsingDarkAppearance(): boolean
  volume(): number

object DocumentPicker
  open(types): Promise<string[]>
  openFile(): Promise<string>
  openFolder(): Promise<string>
  export(path): Promise<string[]>
  exportString(content, name): Promise<string[]>
  exportData(data, name): Promise<string[]>
  exportImage(image, name): Promise<string[]>

class DrawContext()
  size: Size
  respectScreenScale: boolean
  opaque: boolean
  getImage(): Image
  drawImageInRect(image, rect)
  drawImageAtPoint(image, point)
  setFillColor(color)
  setStrokeColor(color)
  setLineWidth(width)
  fill(rect)
  fillRect(rect)
  fillEllipse(rect)
  stroke(rect)
  strokeRect(rect)
  strokeEllipse(rect)
  addPath(path)
  strokePath()
  fillPath()
  drawText(text, point)
  drawTextInRect(text, rect)
  setFont(font)
  setTextColor(color)
  setTextAlignedLeft()
  setTextAlignedCenter()
  setTextAlignedRight()

class FileManager
  static local(): FileManager
  static iCloud(): FileManager
  read(filePath): Data
  readString(filePath): string
  readImage(filePath): Image
  write(filePath, data)
  writeString(filePath, content)
  writeImage(filePath, image)
  remove(filePath)
  move(sourceFilePath, destinationFilePath)
  copy(sourceFilePath, destinationFilePath)
  fileExists(filePath): boolean
  isDirectory(path): boolean
  createDirectory(path, intermediateDirectories)
  temporaryDirectory(): string
  cacheDirectory(): string
  documentsDirectory(): string
  libraryDirectory(): string
  joinPath(lhsPath, rhsPath): string
  allTags(filePath): string[]
  addTag(filePath, tag)
  removeTag(filePath, tag)
  readExtendedAttribute(filePath, name): string
  writeExtendedAttribute(filePath, value, name)
  removeExtendedAttribute(filePath, name)
  allExtendedAttributes(filePath): string[]
  getUTI(filePath): string
  listContents(directoryPath): string[]
  fileName(filePath, includeFileExtension): string
  fileExtension(filePath): string
  bookmarkedPath(name): string
  bookmarkExists(name): boolean
  allFileBookmarks(): object[]
  downloadFileFromiCloud(filePath): Promise<void>
  isFileStoredIniCloud(filePath): boolean
  isFileDownloaded(filePath): boolean
  creationDate(filePath): Date
  modificationDate(filePath): Date
  fileSize(filePath): number

class Font(name, size)
  static systemFont(size): Font
  static italicSystemFont(size): Font
${lines(WEIGHTS, (w) => `  static ${w}SystemFont(size): Font\n  static ${w}MonospacedSystemFont(size): Font\n  static ${w}RoundedSystemFont(size): Font`)}
${lines(TEXT_STYLES, (s) => `  static ${s}(): Font`)}

class Image
  size: Size
  static fromFile(filePath): Image
  static fromData(data): Image

object Keychain
  contains(key): boolean
  set(key, value)
  get(key): string
  remove(key)

class LinearGradient()
  colors: Color[]
  locations: number[]
  startPoint: Point
  endPoint: Point

class ListWidget()
${CONTAINER_MEMBERS}
  refreshAfterDate: Date
  addAccessoryWidgetBackground: boolean
  presentSmall(): Promise<void>
  presentMedium(): Promise<void>
  presentLarge(): Promise<void>
  presentExtraLarge(): Promise<void>
  presentAccessoryInline(): Promise<void>
  presentAccessoryCircular(): Promise<void>
  presentAccessoryRectangular(): Promise<void>

object Location
  current(): Promise<object>
  setAccuracyToBest()
  setAccuracyToTenMeters()
  setAccuracyToHundredMeters()
  setAccuracyToKilometer()
  setAccuracyToThreeKilometers()
  reverseGeocode(latitude, longitude, locale): Promise<object[]>

class Mail()
  toRecipients: string[]
  ccRecipients: string[]
  bccRecipients: string[]
  subject: string
  body: string
  isBodyHTML: boolean
  preferredSendingEmailAddress: string
  send(): Promise<void>
  addImageAttachment(image)
  addFileAttachment(filePath)
  addDataAttachment(data, mimeType, filename)

class Message()
  recipients: string[]
  body: string
  send(): Promise<void>
  addImageAttachment(image)
  addFileAttachment(filePath)
  addDataAttachment(data, mimeType, filename)

class Notification()
  identifier: string
  title: string
  subtitle: string
  body: string
  preferredContentHeight: number
  badge: number
  threadIdentifier: string
  userInfo: object
  sound: string
  openURL: string
  deliveryDate: Date
  nextTriggerDate: Date
  scriptName: string
  actions: object[]
  schedule(): Promise<void>
  remove(): Promise<void>
  setTriggerDate(date)
  setDailyTrigger(hour, minute, repeats)
  setWeeklyTrigger(weekday, hour, minute, repeats)
  addAction(title, url, destructive)
  static current(): Notification
  static allPending(): Promise<Notification[]>
  static allDelivered(): Promise<Notification[]>
  static removeAllPending(): Promise<void>
  static removeAllDelivered(): Promise<void>
  static removePending(identifiers): Promise<void>
  static removeDelivered(identifiers): Promise<void>
  static resetCurrent()

object Pasteboard
  copy(string)
  paste(): string
  copyString(string)
  pasteString(): string
  copyImage(image)
  pasteImage(): Image

class Path()
  move(point)
  addLine(point)
  addRect(rect)
  addEllipse(rect)
  addRoundedRect(rect, cornerWidth, cornerHeight)
  addCurve(point, control1, control2)
  addQuadCurve(point, control)
  addLines(points)
  addRects(rects)
  closeSubpath()

object Photos
  fromLibrary(): Promise<Image>
  fromCamera(): Promise<Image>
  latestPhoto(): Promise<Image>
  latestPhotos(count): Promise<Image[]>
  latestScreenshot(): Promise<Image>
  latestScreenshots(count): Promise<Image[]>
  removeLatestPhoto()
  removeLatestPhotos(count)
  removeLatestScreenshot()
  removeLatestScreenshots(count)
  save(image)

class Point(x, y)
  x: number
  y: number

object QuickLook
  present(item, fullscreen): Promise<void>

class Rect(x, y, width, height)
  x: number
  y: number
  width: number
  height: number
  minX: number
  minY: number
  maxX: number
  maxY: number
  midX: number
  midY: number
  origin: Point
  size: Size

class RelativeDateTimeFormatter()
  locale: string
  string(date, referenceDate): string
  useNamedDateTimeStyle()
  useNumericDateTimeStyle()
  useSpellOutUnitsStyle()
  useFullUnitsStyle()
  useShortUnitsStyle()
  useAbbreviatedUnitsStyle()

class Request(url)
  url: string
  method: string
  headers: object
  body: string
  timeoutInterval: number
  onRedirect: function
  response: object
  allowInsecureRequest: boolean
  load(): Promise<Data>
  loadString(): Promise<string>
  loadJSON(): Promise<object>
  loadImage(): Promise<Image>
  addParameterToMultipart(name, value)
  addFileDataToMultipart(data, mimeType, name, filename)
  addFileToMultipart(filePath, name, filename)
  addImageToMultipart(image, name, filename)

class SFSymbol
  image: Image
  static named(symbolName): SFSymbol
  applyFont(font)
${lines(['UltraLight', 'Thin', 'Light', 'Regular', 'Medium', 'Semibold', 'Bold', 'Heavy', 'Black'], (w) => `  apply${w}Weight()`)}

object Safari
  openInApp(url, fullscreen): Promise<void>
  open(url)

object Script
  name(): string
  complete()
  setShortcutOutput(value)
  setWidget(widget)

object ScriptX
  version: string
  platform: string
  supports(feature): boolean

object ShareSheet
  present(activityItems): Promise<object>

class Size(width, height)
  width: number
  height: number

class Timer()
  timeInterval: number
  repeats: boolean
  schedule(callback)
  invalidate()
  static schedule(timeInterval, repeats, callback): Timer

class UITable()
  showSeparators: boolean
  addRow(row)
  removeRow(row)
  removeAllRows()
  reload()
  present(fullscreen): Promise<void>

class UITableCell
  title: string
  subtitle: string
  titleColor: Color
  subtitleColor: Color
  titleFont: Font
  subtitleFont: Font
  widthWeight: number
  onTap: function
  dismissOnTap: boolean
  leftAligned()
  centerAligned()
  rightAligned()
  static text(title, subtitle): UITableCell
  static image(image): UITableCell
  static imageAtURL(url): UITableCell
  static button(title): UITableCell

class UITableRow()
  cellSpacing: number
  height: number
  isHeader: boolean
  dismissOnSelect: boolean
  onSelect: function
  backgroundColor: Color
  addCell(cell)
  addText(title, subtitle): UITableCell
  addImage(image): UITableCell
  addImageAtURL(url): UITableCell
  addButton(title): UITableCell

object URLScheme
  allParameters(): object
  parameter(name): string
  forOpeningScript(): string
  forOpeningScriptSettings(): string
  forRunningScript(): string

class UUID
  static string(): string

class WebView()
  shouldAllowRequest: function
  loadURL(url): Promise<void>
  loadRequest(request): Promise<void>
  loadHTML(html, baseURL): Promise<void>
  loadFile(fileURL): Promise<void>
  evaluateJavaScript(javaScript, useCallback): Promise<object>
  getHTML(): Promise<string>
  present(fullscreen): Promise<void>
  waitForLoad(): Promise<void>
  static loadHTML(html, baseURL, preferredSize, fullscreen): Promise<void>
  static loadFile(fileURL, preferredSize, fullscreen): Promise<void>
  static loadURL(url, preferredSize, fullscreen): Promise<void>

class WidgetDate
  date: Date
  applyTimeStyle()
  applyDateStyle()
  applyRelativeStyle()
  applyOffsetStyle()
  applyTimerStyle()
${TEXT_MEMBERS}

class WidgetImage
  image: Image
  resizable: boolean
  imageSize: Size
  imageOpacity: number
  cornerRadius: number
  borderWidth: number
  borderColor: Color
  containerRelativeShape: boolean
  tintColor: Color
  url: string
  leftAlignImage()
  centerAlignImage()
  rightAlignImage()
  applyFittingContentMode()
  applyFillingContentMode()

class WidgetSpacer
  length: number

class WidgetStack
${CONTAINER_MEMBERS}
  size: Size
  cornerRadius: number
  borderWidth: number
  borderColor: Color
  topAlignContent()
  centerAlignContent()
  bottomAlignContent()
  layoutHorizontally()
  layoutVertically()

class WidgetText
  text: string
${TEXT_MEMBERS}

class XMLParser(string)
  string: string
  didStartDocument: function
  didEndDocument: function
  didStartElement: function
  didEndElement: function
  foundCharacters: function
  parseErrorOccurred: function
  parse(): boolean

object args
  plainTexts: string[]
  urls: string[]
  fileURLs: string[]
  images: Image[]
  queryParameters: object
  shortcutParameter: object
  widgetParameter: string
  notification: Notification

object config
  runsInApp: boolean
  runsInActionExtension: boolean
  runsWithSiri: boolean
  runsInWidget: boolean
  runsInAccessoryWidget: boolean
  runsInNotification: boolean
  runsFromHomeScreen: boolean
  widgetFamily: string

object console
  log(message)
  warn(message)
  error(message)

object module
  filename: string
  exports: object

hidden TextField
  text: string
  placeholder: string
  isSecure: boolean
  textColor: Color
  font: Font
  setDefaultKeyboard()
  setNumberPadKeyboard()
  setDecimalPadKeyboard()
  setNumbersAndPunctuationKeyboard()
  setPhonePadKeyboard()
  setEmailAddressKeyboard()
  setURLKeyboard()
  setTwitterKeyboard()
  setWebSearchKeyboard()
  leftAlignText()
  centerAlignText()
  rightAlignText()
`;

/** Globale Funktionen. */
export const GLOBAL_FUNCTIONS = [{ name: 'importModule', params: 'name', returns: null }];
