// Contact, ContactsContainer und ContactsGroup wie in Scriptable (contacts.*-Aufrufe, Fähigkeit contacts).
// Änderungen werden gesammelt und erst mit Contact.persistChanges() übertragen.
import { Image, imageBytes } from './image.js';
import { UUID } from './uuid.js';
import { base64Encode, base64Decode } from './encoding.js';
import { msg } from './messages.js';

const CONTACT_TEXTS = ['namePrefix', 'givenName', 'middleName', 'familyName', 'nickname', 'note', 'organizationName', 'departmentName', 'jobTitle'];
const CONTACT_LISTS = ['emailAddresses', 'phoneNumbers', 'postalAddresses', 'socialProfiles', 'urlAddresses', 'dates'];
// „isGiveName…“ ist in Scriptable so geschrieben.
const CONTACT_FLAGS = {
  isNamePrefixAvailable: 'namePrefix', isGiveNameAvailable: 'givenName', isMiddleNameAvailable: 'middleName', isFamilyNameAvailable: 'familyName',
  isNicknameAvailable: 'nickname', isBirthdayAvailable: 'birthday', isEmailAddressesAvailable: 'emailAddresses', isPhoneNumbersAvailable: 'phoneNumbers',
  isPostalAddressesAvailable: 'postalAddresses', isSocialProfilesAvailable: 'socialProfiles', isImageAvailable: 'image', isNoteAvailable: 'note',
  isURLAddressesAvailable: 'urlAddresses', isOrganizationNameAvailable: 'organizationName', isDepartmentNameAvailable: 'departmentName',
  isJobTitleAvailable: 'jobTitle', isDatesAvailable: 'dates',
};

export function createContactsClasses(bridge) {
  let changes = [];
  const idsOf = (list) => (list === null || list === undefined ? null : (Array.isArray(list) ? list : [list]).map((x) => x.identifier));
  const entryFromHost = (e) => (typeof e.date === 'number' ? { identifier: e.identifier, label: e.label, localizedLabel: e.localizedLabel, value: new Date(e.date) } : e);
  const entryToHost = (e) => {
    const { value, ...rest } = e || {};
    if (value instanceof Date) return { ...rest, date: value.getTime() };
    return value === undefined ? rest : { ...rest, value: String(value) };
  };

  class Contact {
    constructor() { fillContact(this, { id: UUID.string() }); }

    get identifier() { return this._id; }

    /** Kontakte der Container; ohne Angabe alle. */
    static async all(containers) { return loadContacts({ containerIds: idsOf(containers), groupIds: null }); }
    static async inGroups(groups) { return loadContacts({ containerIds: null, groupIds: idsOf(groups) }); }

    static add(contact, containerIdentifier = null) {
      changes.push({ type: 'addContact', item: contact, containerId: containerIdentifier ?? null });
    }
    static update(contact) { changes.push({ type: 'updateContact', item: contact }); }
    static delete(contact) { changes.push({ type: 'deleteContact', item: contact }); }

    /** Schlägt das Speichern fehl, bleiben die Änderungen vorgemerkt (ein erneuter Versuch ist möglich). */
    static async persistChanges() {
      if (!changes.length) return;
      const batch = changes;
      const wire = batch.map(({ item, member, ...c }) => ({
        ...c,
        ...(item instanceof Contact ? { contact: contactJSON(item) } : { group: { id: item._id, name: String(item.name ?? '') } }),
        ...(member ? { contact: contactJSON(member) } : {}),
      }));
      changes = [];
      try {
        const r = await bridge.call('contacts.persist', { changes: wire });
        // Neue Einträge bekommen erst jetzt ihre endgültige Kennung.
        for (const c of batch) for (const x of [c.item, c.member]) if (x && r.ids[x._id]) x._id = r.ids[x._id];
      } catch (e) {
        changes = batch.concat(changes);
        throw e;
      }
    }
  }
  for (const [flag, field] of Object.entries(CONTACT_FLAGS)) {
    Object.defineProperty(Contact.prototype, flag, { get() { return this._available === null || this._available.includes(field); } });
  }

  function fillContact(c, p) {
    c._id = p.id;
    c._available = p.available ?? null;
    for (const k of CONTACT_TEXTS) c[k] = p[k] ?? '';
    for (const k of CONTACT_LISTS) c[k] = (p[k] ?? []).map(entryFromHost);
    c.birthday = typeof p.birthday === 'number' ? new Date(p.birthday) : null;
    c.image = p.image ? Image._fromBytes(base64Decode(p.image)) : null;
    c._imageBefore = c.image;
    return c;
  }

  function contactJSON(c) {
    const o = { id: c._id };
    for (const k of CONTACT_TEXTS) o[k] = String(c[k] ?? '');
    for (const k of CONTACT_LISTS) o[k] = (c[k] ?? []).map(entryToHost);
    o.birthday = c.birthday instanceof Date ? c.birthday.getTime() : null;
    // Bild nur schicken, wenn das Script es geändert hat.
    if (c.image !== c._imageBefore) o.image = c.image ? base64Encode(imageBytes(c.image, 'png')) : null;
    return o;
  }

  async function loadContacts(params) {
    const r = await bridge.call('contacts.list', params);
    return r.contacts.map((p) => fillContact(Object.create(Contact.prototype), p));
  }

  class ContactsContainer {
    constructor() {
      throw new TypeError(msg('ContactsContainer hat keinen Konstruktor – ContactsContainer.default() oder all() verwenden.'));
    }
    get identifier() { return this._id; }
    get name() { return this._name; }

    static async all() { return (await loadContainers()).list; }
    static async default() { return (await loadContainers()).standard; }
    static async withIdentifier(identifier) { return (await loadContainers()).list.find((c) => c._id === String(identifier)) ?? null; }
  }

  async function loadContainers() {
    const r = await bridge.call('contacts.containers');
    const list = r.containers.map((p) => Object.assign(Object.create(ContactsContainer.prototype), { _id: p.id, _name: p.name }));
    return { list, standard: list.find((c) => c._id === r.defaultId) ?? null };
  }

  class ContactsGroup {
    constructor() {
      this._id = UUID.string();
      this.name = '';
    }
    get identifier() { return this._id; }

    addMember(contact) { changes.push({ type: 'addMember', item: this, member: contact }); }
    removeMember(contact) { changes.push({ type: 'removeMember', item: this, member: contact }); }

    static async all(containers) {
      const r = await bridge.call('contacts.groups', { containerIds: idsOf(containers) });
      return r.groups.map((p) => Object.assign(new ContactsGroup(), { _id: p.id, name: p.name }));
    }
    static add(group, containerIdentifier = null) { changes.push({ type: 'addGroup', item: group, containerId: containerIdentifier ?? null }); }
    static update(group) { changes.push({ type: 'updateGroup', item: group }); }
    static delete(group) { changes.push({ type: 'deleteGroup', item: group }); }
  }

  return { Contact, ContactsContainer, ContactsGroup };
}
