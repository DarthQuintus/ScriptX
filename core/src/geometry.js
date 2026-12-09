// Point, Size und Rect wie in Scriptable (reine Wertobjekte, Eigenschaften änderbar).

export class Point {
  constructor(x = 0, y = 0) {
    this.x = Number(x);
    this.y = Number(y);
  }
}

export class Size {
  constructor(width = 0, height = 0) {
    this.width = Number(width);
    this.height = Number(height);
  }
}

export class Rect {
  constructor(x = 0, y = 0, width = 0, height = 0) {
    this.x = Number(x);
    this.y = Number(y);
    this.width = Number(width);
    this.height = Number(height);
  }
  get minX() { return Math.min(this.x, this.x + this.width); }
  get maxX() { return Math.max(this.x, this.x + this.width); }
  get midX() { return this.x + this.width / 2; }
  get minY() { return Math.min(this.y, this.y + this.height); }
  get maxY() { return Math.max(this.y, this.y + this.height); }
  get midY() { return this.y + this.height / 2; }
  get origin() { return new Point(this.x, this.y); }
  set origin(p) { this.x = p.x; this.y = p.y; }
  get size() { return new Size(this.width, this.height); }
  set size(s) { this.width = s.width; this.height = s.height; }
  toJSON() { return { x: this.x, y: this.y, width: this.width, height: this.height }; }
}
