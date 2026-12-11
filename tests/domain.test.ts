import { describe, it, expect } from "vitest";
import { SongInputSchema } from "../src/domain/song.js";
import { ErrorCodes } from "../src/domain/errors.js";
import { ok, err } from "../src/shared/result.js";

describe("SongInputSchema", () => {
  it("应接受合法输入", () => {
    const result = SongInputSchema.safeParse({
      lyrics: "[Verse 1]\n月下独酌",
      style: "Chamber Pop",
      title: "月下独酌",
      cleanLyrics: "月下独酌",
    });
    expect(result.success).toBe(true);
  });

  it("应拒绝空歌词", () => {
    const result = SongInputSchema.safeParse({
      lyrics: "",
      style: "Chamber Pop",
      title: "月下独酌",
      cleanLyrics: "月下独酌",
    });
    expect(result.success).toBe(false);
  });

  it("应拒绝超过 5000 字符的歌词", () => {
    const result = SongInputSchema.safeParse({
      lyrics: "a".repeat(5001),
      style: "Chamber Pop",
      title: "月下独酌",
      cleanLyrics: "月下独酌",
    });
    expect(result.success).toBe(false);
  });

  it("应拒绝超过 1000 字符的 Style", () => {
    const result = SongInputSchema.safeParse({
      lyrics: "月下独酌",
      style: "a".repeat(1001),
      title: "月下独酌",
      cleanLyrics: "月下独酌",
    });
    expect(result.success).toBe(false);
  });
});

describe("ErrorCodes", () => {
  it("错误码应为稳定字符串", () => {
    expect(ErrorCodes.LYRICS_TOO_LONG).toBe("LYRICS_TOO_LONG");
    expect(ErrorCodes.SUBMIT_NOT_AUTHORIZED).toBe("SUBMIT_NOT_AUTHORIZED");
    expect(ErrorCodes.GENERATION_TIMEOUT).toBe("GENERATION_TIMEOUT");
    expect(ErrorCodes.AUTH_EXPIRED).toBe("AUTH_EXPIRED");
    expect(ErrorCodes.WAV_INVALID_FORMAT).toBe("WAV_INVALID_FORMAT");
  });
});

describe("ResultEnvelope", () => {
  it("ok() 应返回成功信封", () => {
    const result = ok({ value: 1 });
    expect(result.ok).toBe(true);
    expect(result.data).toEqual({ value: 1 });
    expect(result.warnings).toEqual([]);
  });

  it("err() 应返回错误信封", () => {
    const result = err("ERROR_CODE", "错误消息");
    expect(result.ok).toBe(false);
    expect(result.error.code).toBe("ERROR_CODE");
    expect(result.error.message).toBe("错误消息");
  });

  it("ok() 可携带警告", () => {
    const result = ok("data", ["warning1"]);
    expect(result.warnings).toEqual(["warning1"]);
  });
});
