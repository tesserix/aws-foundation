import assert from "node:assert/strict";
import { test } from "node:test";
import { mkdtempSync, writeFileSync, chmodSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";

const instance = "db-INTIDZYQMZQ65HSYHGPVRMOYII";
const parent = "urn:pulumi:development::mark8ly::sst:aws:Postgres::Db";
const script = resolve(import.meta.dirname, "../ownership.sh");
const external = {
  type: "aws:rds/instance:Instance",
  urn: `${parent}$aws:rds/instance:Instance::DbInstance`,
  id: instance,
  parent,
  external: true,
};
const privateValue = "private-state-value-must-not-leave-verifier";

function verify(resources, options = {}) {
  const dir = mkdtempSync(join(tmpdir(), "shared-rds-proof-"));
  try {
    const fixture = join(dir, "state.json");
    writeFileSync(
      fixture,
      options.body ??
        JSON.stringify({
          version: 3,
          checkpoint: { latest: { resources } },
          protected: privateValue,
        }),
    );
    const aws = join(dir, "aws");
    writeFileSync(
      aws,
      `#!${process.execPath}\n` +
        `
const fs = require("node:fs");
const args = process.argv.slice(2);
if (process.env.FAKE_AWS_FAILURE === "1") process.exit(7);
if (!args.includes("--expected-bucket-owner") || !args.includes("737498657979")) process.exit(8);
if (args[1] === "head-object") {
  console.log(JSON.stringify({size: Number(process.env.FAKE_SIZE || fs.statSync(process.env.STATE_FIXTURE).size), etag: '"verified-etag"'}));
} else if (args[1] === "get-object" && args.includes("--if-match")) {
  fs.copyFileSync(process.env.STATE_FIXTURE, args.at(-1));
} else { process.exit(9); }
`,
    );
    chmodSync(aws, 0o700);
    const result = spawnSync("bash", [script], {
      input: "{}",
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${dir}:${process.env.PATH}`,
        TMPDIR: dir,
        STATE_FIXTURE: fixture,
        FAKE_SIZE: options.size ?? "",
        FAKE_AWS_FAILURE: options.fail ? "1" : "0",
      },
    });
    assert.ok(!result.stdout.includes(privateValue));
    assert.ok(!result.stderr.includes(privateValue));
    return result;
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

function decision(resources) {
  const result = verify(resources);
  assert.equal(result.status, 0, result.stderr);
  return JSON.parse(result.stdout);
}

test("accepts the exact read-only existing instance after all managed dependencies are released", () => {
  assert.deepEqual(decision([external]), { released: "true" });
});

test("rejects an instance still managed by SST", () => {
  assert.deepEqual(decision([{ ...external, external: false }]), {
    released: "false",
  });
});

test("does not let an external record hide a second active owner", () => {
  assert.deepEqual(decision([external, { ...external, external: false }]), {
    released: "false",
  });
});

test("rejects missing or different-instance references", () => {
  assert.deepEqual(decision([]), { released: "false" });
  assert.deepEqual(decision([{ ...external, id: "db-different" }]), {
    released: "false",
  });
});

test("rejects retained managed child resources even with an external instance", () => {
  for (const type of [
    "aws:rds/subnetGroup:SubnetGroup",
    "aws:rds/parameterGroup:ParameterGroup",
    "aws:secretsmanager/secret:Secret",
    "aws:secretsmanager/secretVersion:SecretVersion",
  ]) {
    assert.deepEqual(
      decision([
        external,
        {
          type,
          urn: `${parent}$${type}::DbChild`,
          parent,
          id: "child",
          external: false,
        },
      ]),
      { released: "false" },
    );
  }
});

test("rejects the database security group while SST owns it", () => {
  assert.deepEqual(
    decision([
      external,
      {
        type: "aws:ec2/securityGroup:SecurityGroup",
        urn: "urn:pulumi:development::mark8ly::aws:ec2/securityGroup:SecurityGroup::Db",
        id: "sg-03269522663f1e0c4",
      },
    ]),
    { released: "false" },
  );
});

test("allows unrelated managed app resources", () => {
  assert.deepEqual(
    decision([
      external,
      { type: "aws:lambda/function:Function", urn: "other", id: "app" },
    ]),
    { released: "true" },
  );
});

test("fails closed on unreadable, malformed or oversized state", () => {
  for (const options of [
    { fail: true },
    { body: privateValue },
    { body: "{}" },
    { size: "16777217" },
  ]) {
    const result = verify([], options);
    assert.notEqual(result.status, 0);
    assert.equal(result.stdout.trim(), "");
  }
});


test("rejects a nested managed database child even when its immediate parent is external", () => {
  assert.deepEqual(decision([external, {
    type: "aws:secretsmanager/secretVersion:SecretVersion",
    urn: "urn:pulumi:development::mark8ly::sst:aws:Postgres$aws:secretsmanager/secret:Secret$aws:secretsmanager/secretVersion:SecretVersion::DbNestedVersion",
    parent: "urn:pulumi:development::mark8ly::sst:aws:Postgres$aws:secretsmanager/secret:Secret::DbSecret",
    id: "nested",
  }]), { released: "false" });
});


test("accepts exact non-cloud component-version metadata on a read-only reference", () => {
  assert.deepEqual(decision([external, {
    urn: "urn:pulumi:development::mark8ly::sst:aws:Postgres$sst:sst:Version::DbVersion",
    type: "sst:sst:Version", parent, custom: false, outputs: { target: "Db", version: 2 },
  }]), { released: "true" });
});

test("component-version metadata cannot disguise a custom cloud owner", () => {
  assert.deepEqual(decision([external, {
    urn: "urn:pulumi:development::mark8ly::sst:aws:Postgres$sst:sst:Version::DbVersion",
    type: "sst:sst:Version", parent, custom: true, id: "unexpected-owner",
    outputs: { target: "Db", version: 2 },
  }]), { released: "false" });
});

const sharedClient = {
  type: 'aws:ec2/securityGroup:SecurityGroup', external: true, id: 'sg-063735a2a54bb3fa3',
  urn: 'urn:pulumi:development::mark8ly::aws:ec2/securityGroup:SecurityGroup::SharedApp',
};
const movedApis = ['MarketplaceAdminFunction','MarketplaceStorefrontFunction'].map(name => ({
  type:'aws:lambda/function:Function',
  urn:`urn:pulumi:development::mark8ly::sst:aws:Function$aws:lambda/function:Function::${name}`,
  outputs:{vpcConfig:{vpcId:'vpc-0bdd0f13b1cb22fdd',securityGroupIds:['sg-063735a2a54bb3fa3']},environment:{variables:{DATABASE_ENDPOINT_REVISION:'development-shared-postgres.cjyq4ycy6k97.ap-south-1.rds.amazonaws.com'}}},
}));

test('accepts ownership release after both APIs move to the exact shared network and client group', () => {
  assert.deepEqual(decision([sharedClient,...movedApis]),{released:'true'});
  assert.deepEqual(decision([sharedClient,movedApis[0]]),{released:'false'});
  assert.deepEqual(decision([...movedApis]),{released:'false'});
  assert.deepEqual(decision([sharedClient,...movedApis,{...external,external:false}]),{released:'false'});
  for (const field of ['vpc','group']) {
    const invalid = structuredClone(movedApis);
    if (field==='vpc') invalid[1].outputs.vpcConfig.vpcId='vpc-00fc458c02b82ce74';
    else invalid[1].outputs.vpcConfig.securityGroupIds=['sg-old'];
    assert.deepEqual(decision([sharedClient,...invalid]),{released:'false'});
  }
});
