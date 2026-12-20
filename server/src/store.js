import fs from "node:fs";
import path from "node:path";

/**
 * Tiny JSON file store. Writes are serialized and atomic (tmp file + rename)
 * so a crash cannot leave a half-written db.
 */
export class JsonStore {
  #file;
  #data;
  #queue = Promise.resolve();

  constructor(file) {
    this.#file = file;
    fs.mkdirSync(path.dirname(file), { recursive: true });
    this.#data = fs.existsSync(file)
      ? JSON.parse(fs.readFileSync(file, "utf8"))
      : { keys: [], patches: [] };
    this.#data.keys ??= [];
    this.#data.patches ??= [];
  }

  get data() {
    return this.#data;
  }

  /** Mutate the data through `fn`, then persist. Resolves when written. */
  update(fn) {
    const result = fn(this.#data);
    this.#queue = this.#queue.then(() => {
      const tmp = `${this.#file}.${process.pid}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(this.#data, null, 2));
      fs.renameSync(tmp, this.#file);
    });
    return Promise.resolve(this.#queue).then(() => result);
  }
}
