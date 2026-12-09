// UUID.string() – zufällige UUID (Version 4), groß geschrieben wie in Scriptable.

export const UUID = {
  string() {
    const hex = [];
    for (let i = 0; i < 16; i++) hex.push(Math.floor(Math.random() * 256));
    hex[6] = (hex[6] & 0x0f) | 0x40;
    hex[8] = (hex[8] & 0x3f) | 0x80;
    const h = hex.map((b) => b.toString(16).padStart(2, '0')).join('').toUpperCase();
    return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
  },
};
