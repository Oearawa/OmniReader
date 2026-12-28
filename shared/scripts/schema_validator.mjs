import fs from 'node:fs';
import path from 'node:path';

function matchesType(value, expectedType) {
  switch (expectedType) {
    case 'null':
      return value === null;
    case 'boolean':
      return typeof value === 'boolean';
    case 'string':
      return typeof value === 'string';
    case 'number':
      return typeof value === 'number' && Number.isFinite(value);
    case 'integer':
      return typeof value === 'number' && Number.isInteger(value);
    case 'array':
      return Array.isArray(value);
    case 'object':
      return typeof value === 'object' && value !== null && !Array.isArray(value);
    default:
      return false;
  }
}

export class SchemaRegistry {
  constructor(contractsDir) {
    this.contractsDir = contractsDir;
    this.cache = new Map();
  }

  load(filename) {
    const absPath = path.resolve(this.contractsDir, filename);
    if (!this.cache.has(absPath)) {
      const raw = fs.readFileSync(absPath, 'utf8');
      this.cache.set(absPath, JSON.parse(raw));
    }
    return this.cache.get(absPath);
  }

  validate(schemaFilename, data) {
    const schema = this.load(schemaFilename);
    const errors = [];
    this._validateNode(schema, data, '$', errors);
    return { valid: errors.length === 0, errors };
  }

  _validateNode(schema, data, pointer, errors) {
    if (schema.$ref) {
      const refSchema = this.load(schema.$ref);
      this._validateNode(refSchema, data, pointer, errors);
      return;
    }

    if (schema.type !== undefined) {
      const types = Array.isArray(schema.type) ? schema.type : [schema.type];
      if (!types.some((t) => matchesType(data, t))) {
        errors.push(`${pointer}: expected type ${types.join('|')}, got ${data === null ? 'null' : Array.isArray(data) ? 'array' : typeof data}`);
        return;
      }
    }

    if (schema.const !== undefined && data !== schema.const) {
      errors.push(`${pointer}: expected const ${JSON.stringify(schema.const)}, got ${JSON.stringify(data)}`);
    }

    if (schema.enum !== undefined && !schema.enum.includes(data)) {
      errors.push(`${pointer}: value ${JSON.stringify(data)} not in enum ${JSON.stringify(schema.enum)}`);
    }

    if (typeof data === 'string') {
      if (schema.minLength !== undefined && data.length < schema.minLength) {
        errors.push(`${pointer}: string length ${data.length} < minLength ${schema.minLength}`);
      }
      if (schema.maxLength !== undefined && data.length > schema.maxLength) {
        errors.push(`${pointer}: string length ${data.length} > maxLength ${schema.maxLength}`);
      }
      if (schema.pattern !== undefined) {
        const re = new RegExp(schema.pattern);
        if (!re.test(data)) {
          errors.push(`${pointer}: string ${JSON.stringify(data)} does not match pattern ${schema.pattern}`);
        }
      }
    }

    if (typeof data === 'number') {
      if (schema.minimum !== undefined && data < schema.minimum) {
        errors.push(`${pointer}: number ${data} < minimum ${schema.minimum}`);
      }
      if (schema.maximum !== undefined && data > schema.maximum) {
        errors.push(`${pointer}: number ${data} > maximum ${schema.maximum}`);
      }
    }

    if (Array.isArray(data) && schema.items) {
      data.forEach((item, idx) => {
        this._validateNode(schema.items, item, `${pointer}[${idx}]`, errors);
      });
    }

    if (matchesType(data, 'object')) {
      if (Array.isArray(schema.required)) {
        for (const reqKey of schema.required) {
          if (!Object.prototype.hasOwnProperty.call(data, reqKey)) {
            errors.push(`${pointer}: missing required property "${reqKey}"`);
          }
        }
      }

      const props = schema.properties || {};
      for (const [key, val] of Object.entries(data)) {
        if (Object.prototype.hasOwnProperty.call(props, key)) {
          this._validateNode(props[key], val, `${pointer}.${key}`, errors);
        } else if (schema.additionalProperties === false) {
          errors.push(`${pointer}: unexpected additional property "${key}"`);
        }
      }
    }

    if (Array.isArray(schema.anyOf)) {
      const anyPassed = schema.anyOf.some((sub) => {
        const subErrors = [];
        this._validateNode(sub, data, pointer, subErrors);
        return subErrors.length === 0;
      });
      if (!anyPassed) {
        errors.push(`${pointer}: did not satisfy anyOf constraints`);
      }
    }

    if (Array.isArray(schema.allOf)) {
      for (const sub of schema.allOf) {
        this._validateNode(sub, data, pointer, errors);
      }
    }

    if (schema.if && schema.then) {
      const ifErrors = [];
      this._validateNode(schema.if, data, pointer, ifErrors);
      if (ifErrors.length === 0) {
        this._validateNode(schema.then, data, pointer, errors);
      }
    }
  }
}
