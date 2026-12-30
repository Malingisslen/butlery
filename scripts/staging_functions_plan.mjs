// Decides which Cloud Functions a staging deploy has to send.
//
// Each export of functions/src/index.ts gets a fingerprint of the code it reaches:
// its own modules, followed through relative imports, plus what every function
// shares (production dependencies, compiler options, the statements in index.ts
// that are not exports). Comments and types do not count. Anything this cannot
// read throws: a silent miss would leave old code on staging.

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { parseExports } from './production_guard.mjs';

const sha = (text) => crypto.createHash('sha256').update(text).digest('hex');

/** The lockfile's production packages; a new test tool must not redeploy anything. */
export function productionPackages(lock) {
  return Object.entries(lock.packages)
    .filter(([name, p]) => name && !p.dev)
    .map(([name, p]) => `${name}@${p.version}@${p.integrity || p.resolved || ''}`)
    .sort();
}

/** Map of export name to fingerprint for the checkout at `repo`. */
export function fingerprints(repo) {
  const functionsDir = path.join(repo, 'functions');
  const ts = createRequire(path.join(functionsDir, 'package.json'))('typescript');
  const read = (f) => fs.readFileSync(path.join(functionsDir, f), 'utf8');
  const pkg = JSON.parse(read('package.json'));
  const { compilerOptions } = ts.parseConfigFileTextToJson('tsconfig.json', read('tsconfig.json')).config;
  const emit = (text) => ts.transpileModule(text, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ESNext, removeComments: true },
  }).outputText;

  const resolve = (from, spec) => {
    const base = path.resolve(path.dirname(from), spec);
    const stem = base.replace(/\.js$/, '');
    const hit = [`${stem}.ts`, path.join(stem, 'index.ts'), base]
      .find((f) => fs.existsSync(f) && fs.statSync(f).isFile());
    if (!hit) throw new Error(`cannot resolve "${spec}" from ${path.relative(repo, from)}`);
    return hit;
  };

  // A lazy require of a declared package uses the same lockfile dependency
  // as a static import. Never accept a path, a computed name or an alias.
  const untrackedRequire = (code) => {
    if (!/\brequire\b/.test(code)) return false;
    const source = ts.createSourceFile('runtime.js', code, ts.ScriptTarget.ES2022, true);
    const visit = (node) => {
      if (ts.isIdentifier(node) && node.text === 'require') {
        const call = node.parent;
        if (!ts.isCallExpression(call) || call.expression !== node || call.arguments.length !== 1) return true;
        const spec = call.arguments[0];
        return !ts.isStringLiteral(spec) ||
          !/^(?:@[\w-]+\/)?[\w-][\w.-]*$/.test(spec.text) ||
          !Object.hasOwn(pkg.dependencies ?? {}, spec.text);
      }
      return ts.forEachChild(node, visit);
    };
    return visit(source);
  };

  const modules = new Map();
  const load = (file) => {
    if (!modules.has(file)) {
      const text = fs.readFileSync(file, 'utf8');
      const isTs = file.endsWith('.ts');
      const code = isTs ? emit(text) : text;
      // A file read at run time would change without changing the fingerprint.
      if (isTs && (/\breadFile(Sync)?\b|\b__dirname\b/.test(code) || untrackedRequire(code))) {
        throw new Error(`${path.relative(repo, file)} reads files the fingerprint cannot follow`);
      }
      modules.set(file, {
        hash: sha(code),
        imports: isTs
          ? ts.preProcessFile(text, true, true).importedFiles
            .map((i) => i.fileName).filter((s) => s.startsWith('.')).map((s) => resolve(file, s))
          : [],
      });
    }
    return modules.get(file);
  };
  const reach = (files) => {
    const seen = new Set();
    const queue = [...files];
    while (queue.length) {
      const file = queue.pop();
      if (seen.has(file)) continue;
      seen.add(file);
      queue.push(...load(file).imports);
    }
    return [...seen].map((f) => `${path.relative(functionsDir, f)}:${load(f).hash}`).sort();
  };

  const index = path.join(functionsDir, 'src', 'index.ts');
  const indexText = fs.readFileSync(index, 'utf8');
  const source = ts.createSourceFile(index, indexText, ts.ScriptTarget.ES2022, true);
  // Local name → the file it comes from (null for a package) and what it names there.
  const bindings = new Map();
  const sideEffects = [];
  const statements = [];
  const shared = [];
  for (const node of source.statements) {
    if (ts.isImportDeclaration(node)) {
      const spec = node.moduleSpecifier.text;
      const file = spec.startsWith('.') ? resolve(index, spec) : null;
      const bind = (local, imported) => bindings.set(local.text, { file, from: `${local.text}=${spec}#${imported}` });
      const clause = node.importClause;
      if (!clause) {
        shared.push(`import ${spec}`);
        if (file) sideEffects.push(file);
        continue;
      }
      if (clause.name) bind(clause.name, 'default');
      const named = clause.namedBindings;
      if (named && ts.isNamespaceImport(named)) bind(named.name, '*');
      else for (const e of named?.elements || []) bind(e.name, (e.propertyName || e.name).text);
    } else statements.push(node);
  }
  const used = (node) => {
    const found = new Set();
    const walk = (n) => {
      if (ts.isIdentifier(n) && bindings.has(n.text)) found.add(bindings.get(n.text));
      ts.forEachChild(n, walk);
    };
    walk(node);
    return { files: [...found].map((b) => b.file).filter(Boolean), froms: [...found].map((b) => b.from).sort() };
  };

  const own = new Map();
  const sharedFiles = new Set(sideEffects);
  for (const node of statements) {
    const exported = ts.canHaveModifiers(node)
      && ts.getModifiers(node)?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword);
    if (ts.isExportDeclaration(node) && node.moduleSpecifier?.text.startsWith('.') && node.exportClause && ts.isNamedExports(node.exportClause)) {
      const file = resolve(index, node.moduleSpecifier.text);
      for (const e of node.exportClause.elements) own.set(e.name.text, [(e.propertyName || e.name).text, ...reach([file])]);
    } else if (exported && ts.isVariableStatement(node)) {
      const { files, froms } = used(node);
      const parts = [emit(node.getText(source)), ...froms, ...reach(files)];
      for (const d of node.declarationList.declarations) own.set(d.name.text, parts);
    } else {
      const { files, froms } = used(node);
      shared.push(emit(node.getText(source)), ...froms);
      for (const f of files) sharedFiles.add(f);
    }
  }

  // The production guard reads the same file in its own way; a difference means
  // that one of them misses a function.
  const expected = [...parseExports(indexText)].sort().join();
  if ([...own.keys()].sort().join() !== expected) throw new Error('the exports of functions/src/index.ts were read in two different ways');

  const { predeploy: _, ...deployConfig } = JSON.parse(fs.readFileSync(path.join(repo, 'firebase.json'), 'utf8')).functions;
  const common = JSON.stringify([
    deployConfig, shared, reach(sharedFiles), compilerOptions, pkg.engines, pkg.main, pkg.dependencies,
    productionPackages(JSON.parse(read('package-lock.json'))),
  ]);
  return new Map([...own].map(([name, parts]) => [name, sha(JSON.stringify([common, parts]))]));
}

/**
 * Why each function has to be sent: "new", "changed" or "not ready".
 * `landed` holds the fingerprints of what last reached the project.
 */
export function selectFunctions({ wanted, landed, live, notReady, all = false }) {
  const out = new Map();
  for (const [name, print] of wanted) {
    if (!live.has(name)) out.set(name, 'new');
    else if (all || landed[name] !== print) out.set(name, 'changed');
    else if (notReady.has(name)) out.set(name, 'not ready');
  }
  return out;
}
