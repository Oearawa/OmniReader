export interface ParsedEpubCfi {
  valid: boolean;
  spineIndex: number;
  spineStep: number;
  idAssertion: string | null;
  steps: number[];
  charOffset: number;
  error?: string;
}

const CFI_REGEX: RegExp = /^epubcfi\(\/6\/(\d+)(?:\[([^\]]+)\])?!(\/[^:]+)(?::(\d+))?\)$/;
const STEP_ASSERTION_REGEX: RegExp = /\[[^\]]*\]$/;
const DIGITS_REGEX: RegExp = /^\d+$/;

export function buildEpubCfi(
  spineIndex: number,
  elementSteps: number[] = [4, 2],
  charOffset: number = 0,
  idAssertion: string | null = null
): string {
  if (spineIndex < 0 || !Number.isInteger(spineIndex)) {
    throw new Error(`Invalid spineIndex: ${spineIndex}`);
  }
  const spineStep = (spineIndex + 1) * 2;
  const assertion = idAssertion !== null && idAssertion.length > 0 ? `[${idAssertion}]` : '';
  const steps = elementSteps.length > 0 ? elementSteps : [4, 2];
  const safeOffset = charOffset >= 0 ? Math.floor(charOffset) : 0;
  return `epubcfi(/6/${spineStep}${assertion}!/${steps.join('/')}/1:${safeOffset})`;
}

export function parseEpubCfi(cfi: string | null | undefined): ParsedEpubCfi {
  if (!cfi) {
    return {
      valid: false,
      spineIndex: -1,
      spineStep: -1,
      idAssertion: null,
      steps: [],
      charOffset: 0,
      error: 'empty_input',
    };
  }
  const match = CFI_REGEX.exec(cfi.trim());
  if (match === null) {
    return {
      valid: false,
      spineIndex: -1,
      spineStep: -1,
      idAssertion: null,
      steps: [],
      charOffset: 0,
      error: 'invalid_syntax',
    };
  }
  const spineStep = Number.parseInt(match[1], 10);
  if (!Number.isInteger(spineStep) || spineStep < 2 || spineStep % 2 !== 0) {
    return {
      valid: false,
      spineIndex: -1,
      spineStep: -1,
      idAssertion: null,
      steps: [],
      charOffset: 0,
      error: 'invalid_spine_step',
    };
  }

  const spineIndex = spineStep / 2 - 1;
  const idAssertion = match[2] !== undefined && match[2].length > 0 ? match[2] : null;
  const rawPath = match[3];
  const charOffset = match[4] !== undefined && match[4].length > 0 ? Number.parseInt(match[4], 10) : 0;

  const segments = rawPath.split('/');
  const steps: number[] = [];
  for (let i = 0; i < segments.length; i++) {
    const seg = segments[i];
    if (seg.length === 0) {
      continue;
    }
    const clean = seg.replace(STEP_ASSERTION_REGEX, '');
    if (!DIGITS_REGEX.test(clean)) {
      return {
        valid: false,
        spineIndex: -1,
        spineStep: -1,
        idAssertion: null,
        steps: [],
        charOffset: 0,
        error: 'invalid_path_step',
      };
    }
    steps.push(Number.parseInt(clean, 10));
  }
  if (steps.length === 0) {
    return {
      valid: false,
      spineIndex: -1,
      spineStep: -1,
      idAssertion: null,
      steps: [],
      charOffset: 0,
      error: 'empty_path',
    };
  }

  return {
    valid: true,
    spineIndex: spineIndex,
    spineStep: spineStep,
    idAssertion: idAssertion,
    steps: steps,
    charOffset: charOffset,
  };
}

export function extractSpineIndexFromCfi(cfi: string | null | undefined): number {
  const parsed = parseEpubCfi(cfi);
  return parsed.valid ? parsed.spineIndex : -1;
}

export function compareEpubCfi(cfiA: string, cfiB: string): number {
  const a = parseEpubCfi(cfiA);
  const b = parseEpubCfi(cfiB);
  if (!a.valid || !b.valid) {
    if (cfiA === cfiB) {
      return 0;
    }
    return cfiA < cfiB ? -1 : 1;
  }
  if (a.spineIndex !== b.spineIndex) {
    return a.spineIndex < b.spineIndex ? -1 : 1;
  }
  const minLen = Math.min(a.steps.length, b.steps.length);
  for (let i = 0; i < minLen; i++) {
    if (a.steps[i] !== b.steps[i]) {
      return a.steps[i] < b.steps[i] ? -1 : 1;
    }
  }
  if (a.steps.length !== b.steps.length) {
    return a.steps.length < b.steps.length ? -1 : 1;
  }
  if (a.charOffset !== b.charOffset) {
    return a.charOffset < b.charOffset ? -1 : 1;
  }
  return 0;
}
