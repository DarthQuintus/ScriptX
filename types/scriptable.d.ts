// Typen der Scriptable-API für VS Code & Co. – erzeugt von ScriptX (editor/src/dts.js), nicht von Hand ändern.
// Im Scripts-Ordner zusammen mit jsconfig.json ablegen; ScriptX: Einstellungen › Ordner › „Typen für VS Code …“.
// Parameter sind alle optional und meist ohne genauen Typ; Rückgabetypen stimmen.

declare class Calendar {
  private constructor();
  identifier: string;
  title: string;
  isSubscribed: boolean;
  allowsContentModifications: boolean;
  color: Color;
  supportsAvailability(availability?: any): boolean;
  save(): void;
  remove(): void;
  static forEvents(): Promise<Calendar[]>;
  static forReminders(): Promise<Calendar[]>;
  static forEventsByTitle(title?: string): Promise<Calendar>;
  static forRemindersByTitle(title?: string): Promise<Calendar>;
  static defaultForEvents(): Promise<Calendar>;
  static defaultForReminders(): Promise<Calendar>;
  static createForReminders(title?: string): Promise<Calendar>;
  static findOrCreateForReminders(title?: string): Promise<Calendar>;
  static presentPicker(allowMultiple?: boolean): Promise<Calendar[]>;
}

declare class CalendarEvent {
  constructor();
  identifier: string;
  title: string;
  location: string;
  notes: string;
  startDate: Date;
  endDate: Date;
  isAllDay: boolean;
  attendees: any[];
  availability: string;
  timeZone: string;
  calendar: Calendar;
  addRecurrenceRule(recurrenceRule?: any): void;
  removeAllRecurrenceRules(): void;
  save(): void;
  remove(): void;
  presentEdit(): Promise<CalendarEvent>;
  static presentCreate(): Promise<CalendarEvent>;
  static between(startDate?: Date, endDate?: Date, calendars?: any): Promise<CalendarEvent[]>;
  static today(calendars?: any): Promise<CalendarEvent[]>;
  static tomorrow(calendars?: any): Promise<CalendarEvent[]>;
  static yesterday(calendars?: any): Promise<CalendarEvent[]>;
  static thisWeek(calendars?: any): Promise<CalendarEvent[]>;
  static nextWeek(calendars?: any): Promise<CalendarEvent[]>;
  static lastWeek(calendars?: any): Promise<CalendarEvent[]>;
}

declare class Contact {
  constructor();
  identifier: string;
  namePrefix: string;
  givenName: string;
  middleName: string;
  familyName: string;
  nickname: string;
  note: string;
  organizationName: string;
  departmentName: string;
  jobTitle: string;
  birthday: Date;
  image: Image;
  emailAddresses: any[];
  phoneNumbers: any[];
  postalAddresses: any[];
  socialProfiles: any[];
  urlAddresses: any[];
  dates: any[];
  isNamePrefixAvailable: boolean;
  isGiveNameAvailable: boolean;
  isMiddleNameAvailable: boolean;
  isFamilyNameAvailable: boolean;
  isNicknameAvailable: boolean;
  isBirthdayAvailable: boolean;
  isEmailAddressesAvailable: boolean;
  isPhoneNumbersAvailable: boolean;
  isPostalAddressesAvailable: boolean;
  isSocialProfilesAvailable: boolean;
  isImageAvailable: boolean;
  isNoteAvailable: boolean;
  isURLAddressesAvailable: boolean;
  isOrganizationNameAvailable: boolean;
  isDepartmentNameAvailable: boolean;
  isJobTitleAvailable: boolean;
  isDatesAvailable: boolean;
  static all(containers?: any): Promise<Contact[]>;
  static inGroups(groups?: any): Promise<Contact[]>;
  static add(contact?: any, containerIdentifier?: string): void;
  static update(contact?: any): void;
  static delete(contact?: any): void;
  static persistChanges(): Promise<void>;
}

declare class ContactsContainer {
  private constructor();
  identifier: string;
  name: string;
  static default(): Promise<ContactsContainer>;
  static all(): Promise<ContactsContainer[]>;
  static withIdentifier(identifier?: string): Promise<ContactsContainer>;
}

declare class ContactsGroup {
  constructor();
  identifier: string;
  name: string;
  addMember(contact?: any): void;
  removeMember(contact?: any): void;
  static all(containers?: any): Promise<ContactsGroup[]>;
  static add(group?: any, containerIdentifier?: string): void;
  static update(group?: any): void;
  static delete(group?: any): void;
}

declare const Dictation: {
  start(locale?: string): Promise<string>;
};

declare class RecurrenceRule {
  private constructor();
  static daily(interval?: number): RecurrenceRule;
  static dailyEndDate(interval?: number, endDate?: Date): RecurrenceRule;
  static dailyOccurrenceCount(interval?: number, occurrenceCount?: number): RecurrenceRule;
  static weekly(interval?: number): RecurrenceRule;
  static weeklyEndDate(interval?: number, endDate?: Date): RecurrenceRule;
  static weeklyOccurrenceCount(interval?: number, occurrenceCount?: number): RecurrenceRule;
  static monthly(interval?: number): RecurrenceRule;
  static monthlyEndDate(interval?: number, endDate?: Date): RecurrenceRule;
  static monthlyOccurrenceCount(interval?: number, occurrenceCount?: number): RecurrenceRule;
  static yearly(interval?: number): RecurrenceRule;
  static yearlyEndDate(interval?: number, endDate?: Date): RecurrenceRule;
  static yearlyOccurrenceCount(interval?: number, occurrenceCount?: number): RecurrenceRule;
  static complexWeekly(interval?: number, daysOfTheWeek?: any, setPositions?: any): RecurrenceRule;
  static complexWeeklyEndDate(interval?: number, daysOfTheWeek?: any, setPositions?: any, endDate?: Date): RecurrenceRule;
  static complexWeeklyOccurrenceCount(interval?: number, daysOfTheWeek?: any, setPositions?: any, occurrenceCount?: number): RecurrenceRule;
  static complexMonthly(interval?: number, daysOfTheWeek?: any, daysOfTheMonth?: any, setPositions?: any): RecurrenceRule;
  static complexMonthlyEndDate(interval?: number, daysOfTheWeek?: any, daysOfTheMonth?: any, setPositions?: any, endDate?: Date): RecurrenceRule;
  static complexMonthlyOccurrenceCount(interval?: number, daysOfTheWeek?: any, daysOfTheMonth?: any, setPositions?: any, occurrenceCount?: number): RecurrenceRule;
  static complexYearly(interval?: number, daysOfTheWeek?: any, monthsOfTheYear?: any, weeksOfTheYear?: any, daysOfTheYear?: any, setPositions?: any): RecurrenceRule;
  static complexYearlyEndDate(interval?: number, daysOfTheWeek?: any, monthsOfTheYear?: any, weeksOfTheYear?: any, daysOfTheYear?: any, setPositions?: any, endDate?: Date): RecurrenceRule;
  static complexYearlyOccurrenceCount(interval?: number, daysOfTheWeek?: any, monthsOfTheYear?: any, weeksOfTheYear?: any, daysOfTheYear?: any, setPositions?: any, occurrenceCount?: number): RecurrenceRule;
}

declare class Reminder {
  constructor();
  identifier: string;
  title: string;
  notes: string;
  isCompleted: boolean;
  isOverdue: boolean;
  priority: number;
  dueDate: Date;
  dueDateIncludesTime: boolean;
  completionDate: Date;
  creationDate: Date;
  calendar: Calendar;
  addRecurrenceRule(recurrenceRule?: any): void;
  removeAllRecurrenceRules(): void;
  save(): void;
  remove(): void;
  static all(calendars?: any): Promise<Reminder[]>;
  static allCompleted(calendars?: any): Promise<Reminder[]>;
  static allIncomplete(calendars?: any): Promise<Reminder[]>;
  static scheduled(calendars?: any): Promise<Reminder[]>;
  static completedToday(calendars?: any): Promise<Reminder[]>;
  static completedThisWeek(calendars?: any): Promise<Reminder[]>;
  static completedLastWeek(calendars?: any): Promise<Reminder[]>;
  static completedBetween(startDate?: Date, endDate?: Date, calendars?: any): Promise<Reminder[]>;
  static allDueToday(calendars?: any): Promise<Reminder[]>;
  static allDueTomorrow(calendars?: any): Promise<Reminder[]>;
  static allDueYesterday(calendars?: any): Promise<Reminder[]>;
  static allDueThisWeek(calendars?: any): Promise<Reminder[]>;
  static allDueNextWeek(calendars?: any): Promise<Reminder[]>;
  static allDueLastWeek(calendars?: any): Promise<Reminder[]>;
  static allDueBetween(startDate?: Date, endDate?: Date, calendars?: any): Promise<Reminder[]>;
  static completedDueToday(calendars?: any): Promise<Reminder[]>;
  static completedDueTomorrow(calendars?: any): Promise<Reminder[]>;
  static completedDueYesterday(calendars?: any): Promise<Reminder[]>;
  static completedDueThisWeek(calendars?: any): Promise<Reminder[]>;
  static completedDueNextWeek(calendars?: any): Promise<Reminder[]>;
  static completedDueLastWeek(calendars?: any): Promise<Reminder[]>;
  static completedDueBetween(startDate?: Date, endDate?: Date, calendars?: any): Promise<Reminder[]>;
  static incompleteDueToday(calendars?: any): Promise<Reminder[]>;
  static incompleteDueTomorrow(calendars?: any): Promise<Reminder[]>;
  static incompleteDueYesterday(calendars?: any): Promise<Reminder[]>;
  static incompleteDueThisWeek(calendars?: any): Promise<Reminder[]>;
  static incompleteDueNextWeek(calendars?: any): Promise<Reminder[]>;
  static incompleteDueLastWeek(calendars?: any): Promise<Reminder[]>;
  static incompleteDueBetween(startDate?: Date, endDate?: Date, calendars?: any): Promise<Reminder[]>;
}

declare const Speech: {
  speak(text?: string): void;
};

declare class AI {
  constructor(provider?: string);
  provider: string;
  instructions: string;
  model: string;
  onText: (...args: any[]) => any;
  limits: any;
  tools: any[];
  isBusy: boolean;
  ask(prompt?: string, images?: any): Promise<string>;
  cancel(): void;
  reset(): void;
  static providers(): Promise<any[]>;
}

declare class AITools {
  constructor(name?: string);
  name: string;
  tools: string[];
  isOpen: boolean;
  resources: string[];
  prompts: string[];
  add(tool?: any): AITools;
  remove(name?: string): void;
  addResource(resource?: any): AITools;
  removeResource(name?: string): void;
  addPrompt(prompt?: string): AITools;
  removePrompt(name?: string): void;
  open(): void;
  close(): void;
}

declare class MCPClient {
  constructor(server?: any);
  server: string;
  listTools(): Promise<any[]>;
  callTool(name?: string, args?: any, options?: any): Promise<any>;
  listResources(): Promise<any[]>;
  listResourceTemplates(): Promise<any[]>;
  readResource(uri?: any): Promise<any>;
  listPrompts(): Promise<any[]>;
  getPrompt(name?: string, args?: any): Promise<any>;
  close(): void;
  static servers(): Promise<string[]>;
}

declare class Alert {
  constructor();
  title: string;
  message: string;
  addAction(title?: string): void;
  addDestructiveAction(title?: string): void;
  addCancelAction(title?: string): void;
  addTextField(placeholder?: string, text?: string): TextField;
  addSecureTextField(placeholder?: string, text?: string): TextField;
  textFieldValue(index?: number): string;
  present(): Promise<number>;
  presentAlert(): Promise<number>;
  presentSheet(): Promise<number>;
}

declare class CallbackURL {
  constructor(baseURL?: string);
  addParameter(name?: string, value?: any): void;
  open(): Promise<any>;
  getURL(): string;
}

declare class Color {
  constructor(hex?: string, alpha?: number);
  hex: string;
  red: number;
  green: number;
  blue: number;
  alpha: number;
  static dynamic(lightColor?: Color, darkColor?: Color): Color;
  static black(): Color;
  static darkGray(): Color;
  static lightGray(): Color;
  static white(): Color;
  static gray(): Color;
  static red(): Color;
  static green(): Color;
  static blue(): Color;
  static cyan(): Color;
  static yellow(): Color;
  static magenta(): Color;
  static orange(): Color;
  static purple(): Color;
  static brown(): Color;
  static clear(): Color;
}

declare class Data {
  private constructor();
  toRawString(): string;
  toBase64String(): string;
  getBytes(): number[];
  length: number;
  static fromString(string?: string): Data;
  static fromFile(filePath?: string): Data;
  static fromBase64String(base64String?: string): Data;
  static fromBytes(bytes?: any): Data;
  static fromJPEG(image?: Image): Data;
  static fromPNG(image?: Image): Data;
}

declare class DateFormatter {
  constructor();
  dateFormat: string;
  locale: string;
  string(date?: Date): string;
  date(string?: string): Date;
  useNoDateStyle(): void;
  useNoTimeStyle(): void;
  useShortDateStyle(): void;
  useShortTimeStyle(): void;
  useMediumDateStyle(): void;
  useMediumTimeStyle(): void;
  useLongDateStyle(): void;
  useLongTimeStyle(): void;
  useFullDateStyle(): void;
  useFullTimeStyle(): void;
}

declare class DatePicker {
  constructor();
  initialDate: Date;
  minimumDate: Date;
  maximumDate: Date;
  countdownDuration: number;
  minuteInterval: number;
  pickTime(): Promise<Date>;
  pickDate(): Promise<Date>;
  pickDateAndTime(): Promise<Date>;
  pickCountdownDuration(): Promise<number>;
}

declare const Device: {
  name(): string;
  systemName(): string;
  systemVersion(): string;
  model(): string;
  isPhone(): boolean;
  isPad(): boolean;
  screenSize(): Size;
  screenResolution(): Size;
  screenScale(): number;
  screenBrightness(): number;
  setScreenBrightness(percentage?: any): void;
  isInPortrait(): boolean;
  isInPortraitUpsideDown(): boolean;
  isInLandscapeLeft(): boolean;
  isInLandscapeRight(): boolean;
  isFaceUp(): boolean;
  isFaceDown(): boolean;
  batteryLevel(): number;
  isDischarging(): boolean;
  isCharging(): boolean;
  isFullyCharged(): boolean;
  preferredLanguages(): string[];
  locale(): string;
  language(): string;
  isUsingDarkAppearance(): boolean;
  volume(): number;
};

declare const DocumentPicker: {
  open(types?: any): Promise<string[]>;
  openFile(): Promise<string>;
  openFolder(): Promise<string>;
  export(path?: string): Promise<string[]>;
  exportString(content?: any, name?: string): Promise<string[]>;
  exportData(data?: Data, name?: string): Promise<string[]>;
  exportImage(image?: Image, name?: string): Promise<string[]>;
};

declare class DrawContext {
  constructor();
  size: Size;
  respectScreenScale: boolean;
  opaque: boolean;
  getImage(): Image;
  setFontSize(size?: number): void;
  drawImageInRect(image?: Image, rect?: Rect): void;
  drawImageAtPoint(image?: Image, point?: Point): void;
  setFillColor(color?: Color): void;
  setStrokeColor(color?: Color): void;
  setLineWidth(width?: number): void;
  fill(rect?: Rect): void;
  fillRect(rect?: Rect): void;
  fillEllipse(rect?: Rect): void;
  stroke(rect?: Rect): void;
  strokeRect(rect?: Rect): void;
  strokeEllipse(rect?: Rect): void;
  addPath(path?: Path): void;
  strokePath(): void;
  fillPath(): void;
  drawText(text?: string, point?: Point): void;
  drawTextInRect(text?: string, rect?: Rect): void;
  setFont(font?: Font): void;
  setTextColor(color?: Color): void;
  setTextAlignedLeft(): void;
  setTextAlignedCenter(): void;
  setTextAlignedRight(): void;
}

declare class FileManager {
  private constructor();
  static local(): FileManager;
  static iCloud(): FileManager;
  read(filePath?: string): Data;
  readString(filePath?: string): string;
  readImage(filePath?: string): Image;
  write(filePath?: string, data?: Data): void;
  writeString(filePath?: string, content?: any): void;
  writeImage(filePath?: string, image?: Image): void;
  remove(filePath?: string): void;
  move(sourceFilePath?: any, destinationFilePath?: any): void;
  copy(sourceFilePath?: any, destinationFilePath?: any): void;
  fileExists(filePath?: string): boolean;
  isDirectory(path?: string): boolean;
  createDirectory(path?: string, intermediateDirectories?: any): void;
  temporaryDirectory(): string;
  cacheDirectory(): string;
  documentsDirectory(): string;
  libraryDirectory(): string;
  joinPath(lhsPath?: any, rhsPath?: any): string;
  allTags(filePath?: string): string[];
  addTag(filePath?: string, tag?: string): void;
  removeTag(filePath?: string, tag?: string): void;
  readExtendedAttribute(filePath?: string, name?: string): string;
  writeExtendedAttribute(filePath?: string, value?: any, name?: string): void;
  removeExtendedAttribute(filePath?: string, name?: string): void;
  allExtendedAttributes(filePath?: string): string[];
  getUTI(filePath?: string): string;
  listContents(directoryPath?: any): string[];
  fileName(filePath?: string, includeFileExtension?: any): string;
  fileExtension(filePath?: string): string;
  bookmarkedPath(name?: string): string;
  bookmarkExists(name?: string): boolean;
  allFileBookmarks(): any[];
  downloadFileFromiCloud(filePath?: string): Promise<void>;
  isFileStoredIniCloud(filePath?: string): boolean;
  isFileDownloaded(filePath?: string): boolean;
  creationDate(filePath?: string): Date;
  modificationDate(filePath?: string): Date;
  fileSize(filePath?: string): number;
}

declare class Font {
  constructor(name?: string, size?: number);
  static systemFont(size?: number): Font;
  static italicSystemFont(size?: number): Font;
  static ultraLightSystemFont(size?: number): Font;
  static ultraLightMonospacedSystemFont(size?: number): Font;
  static ultraLightRoundedSystemFont(size?: number): Font;
  static thinSystemFont(size?: number): Font;
  static thinMonospacedSystemFont(size?: number): Font;
  static thinRoundedSystemFont(size?: number): Font;
  static lightSystemFont(size?: number): Font;
  static lightMonospacedSystemFont(size?: number): Font;
  static lightRoundedSystemFont(size?: number): Font;
  static regularSystemFont(size?: number): Font;
  static regularMonospacedSystemFont(size?: number): Font;
  static regularRoundedSystemFont(size?: number): Font;
  static mediumSystemFont(size?: number): Font;
  static mediumMonospacedSystemFont(size?: number): Font;
  static mediumRoundedSystemFont(size?: number): Font;
  static semiboldSystemFont(size?: number): Font;
  static semiboldMonospacedSystemFont(size?: number): Font;
  static semiboldRoundedSystemFont(size?: number): Font;
  static boldSystemFont(size?: number): Font;
  static boldMonospacedSystemFont(size?: number): Font;
  static boldRoundedSystemFont(size?: number): Font;
  static heavySystemFont(size?: number): Font;
  static heavyMonospacedSystemFont(size?: number): Font;
  static heavyRoundedSystemFont(size?: number): Font;
  static blackSystemFont(size?: number): Font;
  static blackMonospacedSystemFont(size?: number): Font;
  static blackRoundedSystemFont(size?: number): Font;
  static largeTitle(): Font;
  static title1(): Font;
  static title2(): Font;
  static title3(): Font;
  static headline(): Font;
  static subheadline(): Font;
  static body(): Font;
  static callout(): Font;
  static footnote(): Font;
  static caption1(): Font;
  static caption2(): Font;
}

declare class Image {
  private constructor();
  size: Size;
  static fromFile(filePath?: string): Image;
  static fromData(data?: Data): Image;
}

declare const Keychain: {
  contains(key?: string): boolean;
  set(key?: string, value?: any): void;
  get(key?: string): string;
  remove(key?: string): void;
};

declare class LinearGradient {
  constructor();
  colors: Color[];
  locations: number[];
  startPoint: Point;
  endPoint: Point;
}

declare class ListWidget {
  constructor();
  backgroundColor: Color;
  backgroundImage: Image;
  backgroundGradient: LinearGradient;
  spacing: number;
  url: string;
  addText(text?: string): WidgetText;
  addDate(date?: Date): WidgetDate;
  addImage(image?: Image): WidgetImage;
  addSpacer(length?: number): WidgetSpacer;
  addStack(): WidgetStack;
  addProgress(value?: any, options?: any): WidgetStack;
  addButton(title?: string, options?: any): void;
  addRefreshButton(title?: string): void;
  addToggle(title?: string, isOn?: boolean, options?: any): void;
  setPadding(top?: number, leading?: number, bottom?: number, trailing?: number): void;
  useDefaultPadding(): void;
  refreshAfterDate: Date;
  addAccessoryWidgetBackground: boolean;
  backgroundStyle: string;
  presentSmall(): Promise<void>;
  presentMedium(): Promise<void>;
  presentLarge(): Promise<void>;
  presentExtraLarge(): Promise<void>;
  presentExtraLargePortrait(): Promise<void>;
  presentAccessoryInline(): Promise<void>;
  presentAccessoryCircular(): Promise<void>;
  presentAccessoryRectangular(): Promise<void>;
}

declare const Location: {
  current(): Promise<any>;
  setAccuracyToBest(): void;
  setAccuracyToTenMeters(): void;
  setAccuracyToHundredMeters(): void;
  setAccuracyToKilometer(): void;
  setAccuracyToThreeKilometers(): void;
  reverseGeocode(latitude?: number, longitude?: number, locale?: string): Promise<any[]>;
};

declare class Mail {
  constructor();
  toRecipients: string[];
  ccRecipients: string[];
  bccRecipients: string[];
  subject: string;
  body: string;
  isBodyHTML: boolean;
  preferredSendingEmailAddress: string;
  send(): Promise<void>;
  addImageAttachment(image?: Image): void;
  addFileAttachment(filePath?: string): void;
  addDataAttachment(data?: Data, mimeType?: any, filename?: string): void;
}

declare class Message {
  constructor();
  recipients: string[];
  body: string;
  send(): Promise<void>;
  addImageAttachment(image?: Image): void;
  addFileAttachment(filePath?: string): void;
  addDataAttachment(data?: Data, mimeType?: any, filename?: string): void;
}

declare class Notification {
  constructor();
  identifier: string;
  title: string;
  subtitle: string;
  body: string;
  preferredContentHeight: number;
  badge: number;
  threadIdentifier: string;
  userInfo: any;
  sound: string;
  openURL: string;
  deliveryDate: Date;
  nextTriggerDate: Date;
  scriptName: string;
  actions: any[];
  schedule(): Promise<void>;
  remove(): Promise<void>;
  setTriggerDate(date?: Date): void;
  setDailyTrigger(hour?: any, minute?: any, repeats?: any): void;
  setWeeklyTrigger(weekday?: any, hour?: any, minute?: any, repeats?: any): void;
  addAction(title?: string, url?: string, destructive?: boolean): void;
  static current(): Notification;
  static allPending(): Promise<Notification[]>;
  static allDelivered(): Promise<Notification[]>;
  static removeAllPending(): Promise<void>;
  static removeAllDelivered(): Promise<void>;
  static removePending(identifiers?: any): Promise<void>;
  static removeDelivered(identifiers?: any): Promise<void>;
  static resetCurrent(): void;
}

declare const Pasteboard: {
  copy(string?: string): void;
  paste(): string;
  copyString(string?: string): void;
  pasteString(): string;
  copyImage(image?: Image): void;
  pasteImage(): Image;
};

declare class Path {
  constructor();
  move(point?: Point): void;
  addLine(point?: Point): void;
  addRect(rect?: Rect): void;
  addEllipse(rect?: Rect): void;
  addRoundedRect(rect?: Rect, cornerWidth?: any, cornerHeight?: any): void;
  addCurve(point?: Point, control1?: any, control2?: any): void;
  addQuadCurve(point?: Point, control?: any): void;
  addLines(points?: any): void;
  addRects(rects?: any): void;
  closeSubpath(): void;
}

declare const Photos: {
  fromLibrary(): Promise<Image>;
  fromCamera(): Promise<Image>;
  latestPhoto(): Promise<Image>;
  latestPhotos(count?: any): Promise<Image[]>;
  latestScreenshot(): Promise<Image>;
  latestScreenshots(count?: any): Promise<Image[]>;
  removeLatestPhoto(): void;
  removeLatestPhotos(count?: any): void;
  removeLatestScreenshot(): void;
  removeLatestScreenshots(count?: any): void;
  save(image?: Image): void;
};

declare class Point {
  constructor(x?: number, y?: number);
  x: number;
  y: number;
}

declare const QuickLook: {
  present(item?: any, fullscreen?: boolean): Promise<void>;
};

declare class Rect {
  constructor(x?: number, y?: number, width?: number, height?: number);
  x: number;
  y: number;
  width: number;
  height: number;
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
  midX: number;
  midY: number;
  origin: Point;
  size: Size;
}

declare class RelativeDateTimeFormatter {
  constructor();
  locale: string;
  string(date?: Date, referenceDate?: any): string;
  useNamedDateTimeStyle(): void;
  useNumericDateTimeStyle(): void;
  useSpellOutUnitsStyle(): void;
  useFullUnitsStyle(): void;
  useShortUnitsStyle(): void;
  useAbbreviatedUnitsStyle(): void;
}

declare class Request {
  constructor(url?: string);
  url: string;
  method: string;
  headers: any;
  body: string;
  timeoutInterval: number;
  onRedirect: (...args: any[]) => any;
  response: any;
  allowInsecureRequest: boolean;
  load(): Promise<Data>;
  loadString(): Promise<string>;
  loadJSON(): Promise<any>;
  loadImage(): Promise<Image>;
  addParameterToMultipart(name?: string, value?: any): void;
  addFileDataToMultipart(data?: Data, mimeType?: any, name?: string, filename?: string): void;
  addFileToMultipart(filePath?: string, name?: string, filename?: string): void;
  addImageToMultipart(image?: Image, name?: string, filename?: string): void;
}

declare class SFSymbol {
  private constructor();
  image: Image;
  static named(symbolName?: string): SFSymbol;
  applyFont(font?: Font): void;
  applyUltraLightWeight(): void;
  applyThinWeight(): void;
  applyLightWeight(): void;
  applyRegularWeight(): void;
  applyMediumWeight(): void;
  applySemiboldWeight(): void;
  applyBoldWeight(): void;
  applyHeavyWeight(): void;
  applyBlackWeight(): void;
}

declare const Safari: {
  openInApp(url?: string, fullscreen?: boolean): Promise<void>;
  open(url?: string): void;
};

declare const Script: {
  name(): string;
  complete(): void;
  setShortcutOutput(value?: any): void;
  setWidget(widget?: any): void;
};

declare const ScriptX: {
  version: string;
  platform: string;
  supports(feature?: string): boolean;
  setMenuBar(menu?: any): void;
};

declare const ShareSheet: {
  present(activityItems?: any): Promise<any>;
};

declare class Size {
  constructor(width?: number, height?: number);
  width: number;
  height: number;
}

declare class Timer {
  constructor();
  timeInterval: number;
  repeats: boolean;
  schedule(callback?: any): void;
  invalidate(): void;
  static schedule(timeInterval?: number, repeats?: any, callback?: any): Timer;
}

declare class UITable {
  constructor();
  showSeparators: boolean;
  addRow(row?: any): void;
  removeRow(row?: any): void;
  removeAllRows(): void;
  reload(): void;
  present(fullscreen?: boolean): Promise<void>;
}

declare class UITableCell {
  private constructor();
  title: string;
  subtitle: string;
  titleColor: Color;
  subtitleColor: Color;
  titleFont: Font;
  subtitleFont: Font;
  widthWeight: number;
  onTap: (...args: any[]) => any;
  dismissOnTap: boolean;
  leftAligned(): void;
  centerAligned(): void;
  rightAligned(): void;
  static text(title?: string, subtitle?: any): UITableCell;
  static image(image?: Image): UITableCell;
  static imageAtURL(url?: string): UITableCell;
  static button(title?: string): UITableCell;
}

declare class UITableRow {
  constructor();
  cellSpacing: number;
  height: number;
  isHeader: boolean;
  dismissOnSelect: boolean;
  onSelect: (...args: any[]) => any;
  backgroundColor: Color;
  addCell(cell?: any): void;
  addText(title?: string, subtitle?: any): UITableCell;
  addImage(image?: Image): UITableCell;
  addImageAtURL(url?: string): UITableCell;
  addButton(title?: string): UITableCell;
}

declare const URLScheme: {
  allParameters(): any;
  parameter(name?: string): string;
  forOpeningScript(): string;
  forOpeningScriptSettings(): string;
  forRunningScript(): string;
};

declare class UUID {
  private constructor();
  static string(): string;
}

declare class WebView {
  constructor();
  shouldAllowRequest: (...args: any[]) => any;
  loadURL(url?: string): Promise<void>;
  loadRequest(request?: any): Promise<void>;
  loadHTML(html?: string, baseURL?: string): Promise<void>;
  loadFile(fileURL?: any): Promise<void>;
  evaluateJavaScript(javaScript?: any, useCallback?: any): Promise<any>;
  getHTML(): Promise<string>;
  present(fullscreen?: boolean): Promise<void>;
  waitForLoad(): Promise<void>;
  static loadHTML(html?: string, baseURL?: string, preferredSize?: any, fullscreen?: boolean): Promise<void>;
  static loadFile(fileURL?: any, preferredSize?: any, fullscreen?: boolean): Promise<void>;
  static loadURL(url?: string, preferredSize?: any, fullscreen?: boolean): Promise<void>;
}

declare class WidgetDate {
  private constructor();
  date: Date;
  applyTimeStyle(): void;
  applyDateStyle(): void;
  applyRelativeStyle(): void;
  applyOffsetStyle(): void;
  applyTimerStyle(): void;
  textColor: Color;
  font: Font;
  textOpacity: number;
  lineLimit: number;
  minimumScaleFactor: number;
  shadowColor: Color;
  shadowRadius: number;
  shadowOffset: Point;
  url: string;
  leftAlignText(): void;
  centerAlignText(): void;
  rightAlignText(): void;
}

declare class WidgetImage {
  private constructor();
  image: Image;
  resizable: boolean;
  imageSize: Size;
  imageOpacity: number;
  cornerRadius: number;
  borderWidth: number;
  borderColor: Color;
  containerRelativeShape: boolean;
  tintColor: Color;
  url: string;
  leftAlignImage(): void;
  centerAlignImage(): void;
  rightAlignImage(): void;
  applyFittingContentMode(): void;
  applyFillingContentMode(): void;
}

declare class WidgetSpacer {
  private constructor();
  length: number;
}

declare class WidgetStack {
  private constructor();
  backgroundColor: Color;
  backgroundImage: Image;
  backgroundGradient: LinearGradient;
  spacing: number;
  url: string;
  addText(text?: string): WidgetText;
  addDate(date?: Date): WidgetDate;
  addImage(image?: Image): WidgetImage;
  addSpacer(length?: number): WidgetSpacer;
  addStack(): WidgetStack;
  addProgress(value?: any, options?: any): WidgetStack;
  addButton(title?: string, options?: any): void;
  addRefreshButton(title?: string): void;
  addToggle(title?: string, isOn?: boolean, options?: any): void;
  setPadding(top?: number, leading?: number, bottom?: number, trailing?: number): void;
  useDefaultPadding(): void;
  size: Size;
  cornerRadius: number;
  borderWidth: number;
  borderColor: Color;
  setAction(title?: string, options?: any): void;
  topAlignContent(): void;
  centerAlignContent(): void;
  bottomAlignContent(): void;
  layoutHorizontally(): void;
  layoutVertically(): void;
}

declare class WidgetText {
  private constructor();
  text: string;
  textColor: Color;
  font: Font;
  textOpacity: number;
  lineLimit: number;
  minimumScaleFactor: number;
  shadowColor: Color;
  shadowRadius: number;
  shadowOffset: Point;
  url: string;
  leftAlignText(): void;
  centerAlignText(): void;
  rightAlignText(): void;
}

declare class XMLParser {
  constructor(string?: string);
  string: string;
  didStartDocument: (...args: any[]) => any;
  didEndDocument: (...args: any[]) => any;
  didStartElement: (...args: any[]) => any;
  didEndElement: (...args: any[]) => any;
  foundCharacters: (...args: any[]) => any;
  parseErrorOccurred: (...args: any[]) => any;
  parse(): boolean;
}

declare const args: {
  plainTexts: string[];
  urls: string[];
  fileURLs: string[];
  images: Image[];
  queryParameters: any;
  shortcutParameter: any;
  widgetParameter: string;
  widgetAction: any;
  menuBarAction: string;
  trigger: string;
  siriShortcutArguments: any;
  all: any[];
  length: number;
  notification: Notification;
};

declare const config: {
  runsInApp: boolean;
  runsInActionExtension: boolean;
  runsWithSiri: boolean;
  runsInWidget: boolean;
  runsInAccessoryWidget: boolean;
  runsInNotification: boolean;
  runsFromHomeScreen: boolean;
  widgetFamily: string;
  runsInMenuBar: boolean;
  runsForTools: boolean;
  runsOnSchedule: boolean;
};

declare const console: {
  log(message?: string): void;
  warn(message?: string): void;
  error(message?: string): void;
  logError(message?: string): void;
};

declare const module: {
  filename: string;
  exports: any;
};

interface TextField {
  text: string;
  placeholder: string;
  isSecure: boolean;
  textColor: Color;
  font: Font;
  setDefaultKeyboard(): void;
  setNumberPadKeyboard(): void;
  setDecimalPadKeyboard(): void;
  setNumbersAndPunctuationKeyboard(): void;
  setPhonePadKeyboard(): void;
  setEmailAddressKeyboard(): void;
  setURLKeyboard(): void;
  setTwitterKeyboard(): void;
  setWebSearchKeyboard(): void;
  leftAlignText(): void;
  centerAlignText(): void;
  rightAlignText(): void;
}

declare function importModule(name?: string): any;
declare function btoa(text?: string): string;
declare function atob(base64?: any): string;
