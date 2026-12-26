import { assert, assertEquals } from "jsr:@std/assert@1";
import { cleanMessage, logFailure, logInfo } from "./log.ts";

function capture(kind: "error" | "log", run: () => void): string[] {
  const lines: string[] = [];
  const original = console[kind];
  console[kind] = (...args: unknown[]) => lines.push(args.map(String).join(" "));
  try {
    run();
  } finally {
    console[kind] = original;
  }
  return lines;
}

Deno.test("logFailure writes one JSON line with level, fn, event_id, status and error", () => {
  const lines = capture("error", () => logFailure("stripe-webhook", "evt_123", 500, new Error("db down")));
  assertEquals(lines.length, 1);
  assertEquals(JSON.parse(lines[0]), {
    level: "error",
    fn: "stripe-webhook",
    event_id: "evt_123",
    status: 500,
    error: "db down",
  });
});

Deno.test("logFailure takes a null event id and a plain string", () => {
  const lines = capture("error", () => logFailure("pk-webhook", null, 400, "bad"));
  const line = JSON.parse(lines[0]);
  assertEquals(line.event_id, null);
  assertEquals(line.error, "bad");
});

Deno.test("long messages are cut to 300 characters", () => {
  const lines = capture("error", () => logFailure("push-dispatch", null, 500, new Error("x ".repeat(400))));
  assertEquals(JSON.parse(lines[0]).error.length, 300);
});

Deno.test("an email address never reaches the log", () => {
  const lines = capture("error", () =>
    logFailure("stripe-webhook", "evt_1", 500, new Error("no family for someone@example.com today"))
  );
  assert(!lines[0].includes("someone@example.com"));
  assert(!lines[0].includes("@example.com"));
  assertEquals(JSON.parse(lines[0]).error, "no family for [email] today");
});

Deno.test("tokens and card-like numbers never reach the log", () => {
  const token = "dGhpcy1pcy1hLWZha2UtcHVzaC10b2tlbi1mb3ItdGVzdHMtb25seQ";
  const message = cleanMessage(`Bearer abc.def send to ${token} card 4242 4242 4242 4242`);
  assert(!message.includes("abc.def"));
  assert(!message.includes(token));
  assert(!message.includes("4242 4242"));
});

Deno.test("logInfo writes one info line without an error", () => {
  const lines = capture("log", () => logInfo("livekit-webhook", "EV_1", 200));
  assertEquals(JSON.parse(lines[0]), { level: "info", fn: "livekit-webhook", event_id: "EV_1", status: 200 });
});
