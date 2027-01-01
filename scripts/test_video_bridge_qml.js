#!/usr/bin/env node
"use strict";

const assert = require("assert");
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const qmlPath = path.join(__dirname, "..", "SkwdTransitions.qml");
const qml = fs.readFileSync(qmlPath, "utf8");
const hookPath = path.join(__dirname, "..", "DankDashWallpaperHook.qml");
const hook = fs.readFileSync(hookPath, "utf8");

function propertyHandlerSource(name) {
    const marker = `${name}: {`;
    const start = qml.indexOf(marker);
    if (start < 0) throw new Error(`missing ${name}`);
    const open = qml.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < qml.length; i++) {
        if (qml[i] === "{") depth++;
        if (qml[i] === "}") {
            depth--;
            if (depth === 0) return qml.slice(open + 1, i);
        }
    }
    throw new Error(`unterminated ${name}`);
}

function functionSource(name) {
    const marker = `function ${name}(`;
    const start = qml.indexOf(marker);
    if (start < 0) throw new Error(`missing ${name}`);
    const open = qml.indexOf("{", start);
    if (open < 0) throw new Error(`missing body for ${name}`);
    let depth = 0;
    for (let i = open; i < qml.length; i++) {
        if (qml[i] === "{") depth++;
        if (qml[i] === "}") {
            depth--;
            if (depth === 0) return qml.slice(start, i + 1);
        }
    }
    throw new Error(`unterminated ${name}`);
}

function handlerSource(processId, handlerName) {
    const processStart = qml.indexOf(`id: ${processId}`);
    if (processStart < 0) throw new Error(`missing process ${processId}`);
    const marker = `${handlerName}: {`;
    const start = qml.indexOf(marker, processStart);
    if (start < 0) throw new Error(`missing ${processId}.${handlerName}`);
    const open = qml.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < qml.length; i++) {
        if (qml[i] === "{") depth++;
        if (qml[i] === "}") {
            depth--;
            if (depth === 0) return qml.slice(open + 1, i);
        }
    }
    throw new Error(`unterminated ${processId}.${handlerName}`);
}

function makeContext() {
    const monitor = { value: "/cache/master.jpg" };
    const applied = [];
    const context = {
        console,
        JSON,
        Object,
        String,
        Number,
        Math,
        Date,
        Qt: { callLater: fn => fn() },
        Quickshell: { screens: [{ name: "DP-1" }] },
        SessionData: {
            perMonitorWallpaper: true,
            wallpaperPath: "/cache/master.jpg",
            getMonitorWallpaper: () => monitor.value,
            saveSettings: () => {},
        },
        CompositorService: { isNiri: false },
        enabled: true,
        videoPlaybackBackend: "skwd-paper",
        videoBridgeProc: { running: false },
        videoResolveProc: { running: false },
        videoBridgeCleanupProc: { running: false },
        videoBridgeCleanupTimer: { restart: () => {} },
        enqueueWeControl: () => {},
        setActiveWeMonitor: () => {},
        setActiveVideoMonitor: () => {},
        stopWeOnScreen: () => {},
        syncAllVideoScreens: () => {},
        root: {
            enabled: true,
            videoPlaybackBackend: "skwd-paper",
            effectiveVideoPolicy: "allow",
            effectiveWeScenePolicy: "allow",
            _videoBridgeGlobalGen: 0,
            _videoBridgeGenByScreen: {},
            _powerProfileGen: 0,
            _videoBridgeBackendGeneration: 0,
            _videoBridgeSourceById: {},
            _videoBridgeMasterDir: "",
            _videoBridgeSessionChecked: {},
            _videoBridgeExpectedPaths: {},
            _videoBridgeFailedPaths: {},
            _videoBridgeQueue: [],
            _videoBridgeCurrent: null,
            _videoResolveQueue: [],
            _videoResolveCurrent: null,
            _videoBridgeCleanupPending: false,
            _deferredApplyQueue: [],
            _activeDeferredApply: null,
            _savedAnimatedBeforePower: {},
            _pendingApplyPath: "",
            _pendingPreserveCycling: false,
            _waitingVideoPoster: false,
            _drainingDeferredApply: false,
            _applyBridgeBypass: false,
            _committingApply: false,
            _applySeq: 0,
            activeVideoMonitors: {},
            _videoBridgeExpectedPaths: {},
            steamWorkshopDir: "",
            wePaperLayer: "",
            weEnabled: false,
            videoMaxFps: 60,
            weIdlePauseSeconds: 0,
            videoOverviewLiveBlur: false,
            weOverviewBlurActive: false,
            videoDim: 0,
            powerSceneCap: 0,
            buildSceneOptPayload: () => ({}),
            buildDaemonEnvPayload: () => ({}),
            rememberVideoBridgeSessionPath: () => {},
            rememberVideoBridgeLegacyPath: () => {},
            setCyclingFolderForVideoSource: () => true,
            isSavedAnimatedStillActive: () => false,
            drainVideoBridgeCleanup: () => {},
            applyWallpaperWithCover: (path, screen) => applied.push({ path, screen }),
        },
        applied,
        monitor,
    };
    context.stripFileScheme = value => String(value || "").replace(/^file:\/\//, "");
    context.extractVideoBridgeId = value => /vid|master|alias|clip/.test(String(value || "")) ? "vid" : "";
    context.isVideoPath = value => /\.(mp4|webm|mkv|mov)$/i.test(String(value || ""));
    context.resolveScreenWallpaper = () => monitor.value;
    context.root.stripFileScheme = context.stripFileScheme;
    context.root.extractVideoBridgeId = context.extractVideoBridgeId;
    context.root.isVideoPath = context.isVideoPath;
    context.root.resolveScreenWallpaper = context.resolveScreenWallpaper;
    context.root.isSessionBridgePath = value => /alias|session/.test(String(value || ""));
    vm.createContext(context);

    const functions = [
        "isExpectedWallpaperPath",
        "resolveVideoBridgePathOnly",
        "drainVideoResolveQueue",
        "drainVideoBridgeQueue",
        "syncVideoForScreen",
        "restoreOriginalVideoOnScreen",
        "enqueueDeferredApply",
        "drainDeferredApplyQueue",
        "onResolveVideoBridgeRequested",
    ];
    for (const name of functions) {
        vm.runInContext(functionSource(name), context);
        context.root[name] = context[name];
    }
    vm.runInContext(`function __backendChanged() {${propertyHandlerSource("onVideoPlaybackBackendChanged")}}`, context);
    // The handler is named by its QML property, not by a process id.
    context.root.onVideoPlaybackBackendChanged = context.__backendChanged;
    vm.runInContext(`function __resolveStarted() {${handlerSource("videoResolveProc", "onStarted")}}`, context);
    context.root.videoResolveProcStarted = context.__resolveStarted;
    vm.runInContext(`function __resolveFinished(text) {${handlerSource("videoResolveProc", "onStreamFinished")}}`, context);
    context.root.videoResolveProcFinished = context.__resolveFinished;
    vm.runInContext(`function __resolveExited() {${handlerSource("videoResolveProc", "onExited")}}`, context);
    context.root.videoResolveProcExited = context.__resolveExited;
    return context;
}

let failures = 0;
let passes = 0;
function test(name, fn) {
    try {
        fn();
        passes++;
        console.log(`ok ${passes + failures} - ${name}`);
    } catch (error) {
        failures++;
        console.error(`not ok ${passes + failures} - ${name}`);
        console.error(error && error.stack ? error.stack : error);
    }
}

function resolveRequest(ctx) {
    if (ctx.root._videoResolveCurrent) return ctx.root._videoResolveCurrent;
    return ctx.root._videoResolveQueue[0];
}

test("sync does not mark before acceptance and retries after an error", () => {
    const ctx = makeContext();
    let calls = 0;
    ctx.root.resolveVideoBridgePathOnly = () => { calls++; };
    const wallpaper = "/cache/master [vid-vid].jpg";
    ctx.syncVideoForScreen("DP-1", wallpaper);
    assert.strictEqual(calls, 1);
    assert.strictEqual(Object.keys(ctx.root._videoBridgeSessionChecked).length, 0);
    ctx.root._videoResolveCurrent = {
        screenName: "DP-1",
        videoId: "vid",
        applyAfterResolve: true,
        markBridgeFailed: false,
        expectedPath: "",
        mode: "migrate",
    };
    ctx.root.videoResolveProcFinished('{"type":"error","message":"boom"}');
    assert.strictEqual(Object.keys(ctx.root._videoBridgeSessionChecked).length, 0);
    ctx.syncVideoForScreen("DP-1", wallpaper);
    assert.strictEqual(calls, 2);
});

test("accepted resolution marks the screen/video key", () => {
    const ctx = makeContext();
    ctx.root._videoResolveCurrent = {
        screenName: "DP-1",
        videoId: "vid",
        applyAfterResolve: false,
        markBridgeFailed: false,
        expectedPath: "",
        expectedPerMonitor: true,
        backendAtRequest: "skwd-paper",
        backendGeneration: 0,
        mode: "migrate",
    };
    ctx.root.videoResolveProcFinished(JSON.stringify({
        type: "video_bridge_resolved",
        video_path: "/library/clip.mp4",
        bridge_path: "/cache/master.jpg",
        master_bridge_dir: "/cache",
        poster_available: true,
        session_path: "/cache/master.jpg",
        session_path_is_alias: false,
        legacy_session_path: "",
    }));
    assert.strictEqual(ctx.root._videoBridgeSessionChecked["DP-1|vid"], true);
    assert.strictEqual(ctx.root._videoBridgeSourceById.vid, "/library/clip.mp4");
});

test("pending resolve requests are deduplicated", () => {
    const ctx = makeContext();
    ctx.root.resolveVideoBridgePathOnly("vid", "DP-1", true, "/cache/master.jpg", true);
    ctx.root.resolveVideoBridgePathOnly("vid", "DP-1", true, "/cache/master.jpg", true);
    assert.strictEqual(ctx.root._videoResolveQueue.length + (ctx.root._videoResolveCurrent ? 1 : 0), 1);
});

test("prepare and resolve drains exclude each other", () => {
    const resolveCtx = makeContext();
    resolveCtx.root._videoResolveQueue.push({ screenName: "DP-1", videoId: "vid" });
    resolveCtx.videoBridgeProc.running = true;
    resolveCtx.root.drainVideoResolveQueue();
    assert.strictEqual(resolveCtx.videoResolveProc.running, false);
    assert.strictEqual(resolveCtx.root._videoResolveQueue.length, 1);

    const prepareCtx = makeContext();
    prepareCtx.root._videoBridgeQueue.push({ screenName: "DP-1", videoPath: "/library/clip.mp4" });
    prepareCtx.videoResolveProc.running = true;
    prepareCtx.root.drainVideoBridgeQueue();
    assert.strictEqual(prepareCtx.videoBridgeProc.running, false);
    assert.strictEqual(prepareCtx.root._videoBridgeQueue.length, 1);
});

test("resolve exit drains the prepare queue too", () => {
    const ctx = makeContext();
    ctx.root._videoResolveCurrent = null;
    ctx.root._videoBridgeQueue.push({ screenName: "DP-1", videoPath: "/library/clip.mp4" });
    ctx.root.videoResolveProcExited();
    assert.strictEqual(ctx.root._videoBridgeQueue.length, 0);
    assert.strictEqual(ctx.videoBridgeProc.running, true);
});

test("query resolution is read-only and carries the monitor", () => {
    const ctx = makeContext();
    ctx.root.resolveVideoBridgePathOnly("vid", "DP-1", false, "/cache/master.jpg", true, "query");
    const req = resolveRequest(ctx);
    assert.strictEqual(req.screenName, "DP-1");
    assert.strictEqual(req.mode, "query");
    assert.strictEqual(req.expectedPerMonitor, true);

    let written = null;
    const processCtx = makeContext();
    processCtx.root._videoResolveCurrent = { videoId: "vid", mode: "query" };
    processCtx.write = payload => { written = JSON.parse(payload.trim()); };
    processCtx.videoResolveProcStarted = processCtx.__resolveStarted;
    processCtx.videoResolveProcStarted();
    assert.strictEqual(written.mode, "query");
});

test("DankDash query signal passes monitor and query mode", () => {
    const ctx = makeContext();
    let args = null;
    ctx.root.resolveVideoBridgePathOnly = (...values) => { args = values; };
    ctx.root.onResolveVideoBridgeRequested("vid", "DP-1");
    assert.strictEqual(args[0], "vid");
    assert.strictEqual(args[1], "DP-1");
    assert.strictEqual(args[5], "query");
    assert.ok(/signal resolveVideoBridgeRequested\(string videoId, string screenName\)/.test(hook));
    assert.ok(/resolveVideoBridgeRequested\(vidId, scr\)/.test(hook));
});

test("query response updates source map without applying or marking", () => {
    const ctx = makeContext();
    ctx.root._videoResolveCurrent = {
        screenName: "DP-1",
        videoId: "vid",
        applyAfterResolve: false,
        expectedPath: "",
        expectedPerMonitor: true,
        mode: "query",
    };
    ctx.root.videoResolveProcFinished(JSON.stringify({
        type: "video_bridge_resolved",
        video_path: "/library/clip.mp4",
        bridge_path: "/cache/master.jpg",
        master_bridge_dir: "/cache",
        poster_available: true,
        session_path: "/library/clip [vid-vid].jpg",
        session_path_is_alias: true,
        legacy_session_path: "",
        read_only: true,
    }));
    assert.strictEqual(ctx.root._videoBridgeSourceById.vid, "/library/clip.mp4");
    assert.strictEqual(ctx.root._deferredApplyQueue.length, 0);
    assert.strictEqual(ctx.applied.length, 0);
    assert.strictEqual(Object.keys(ctx.root._videoBridgeSessionChecked).length, 0);
});

test("stale backend migrations are dropped at drain", () => {
    const ctx = makeContext();
    ctx.root.videoPlaybackBackend = "dms";
    ctx.videoPlaybackBackend = "dms";
    ctx.root._videoBridgeBackendGeneration = 1;
    ctx.videoBridgeCleanupProc.running = true;
    ctx.root.enqueueDeferredApply({
        path: "/library/clip [vid-vid].jpg",
        screenName: "DP-2",
        requiredBackend: "skwd-paper",
        backendGeneration: 0,
    });
    ctx.videoBridgeCleanupProc.running = false;
    ctx.root.drainDeferredApplyQueue();
    assert.strictEqual(ctx.applied.length, 0);
    assert.strictEqual(ctx.root._deferredApplyQueue.length, 0);
});

test("backend change purges old-generation migrations", () => {
    const ctx = makeContext();
    ctx.root.videoPlaybackBackend = "skwd-paper";
    ctx.videoPlaybackBackend = "skwd-paper";
    ctx.root._videoBridgeBackendGeneration = 0;
    ctx.root._videoBridgeSourceById = {};
    ctx.root.activeVideoMonitors = {};
    ctx.videoBridgeCleanupProc.running = true;
    ctx.root._deferredApplyQueue = [{
        path: "/library/clip [vid-vid].jpg",
        screenName: "DP-2",
        requiredBackend: "skwd-paper",
        backendGeneration: 0,
    }];
    ctx.root.videoPlaybackBackend = "dms";
    ctx.videoPlaybackBackend = "dms";
    ctx.root.onVideoPlaybackBackendChanged();
    assert.strictEqual(ctx.root._videoBridgeBackendGeneration, 1);
    assert.strictEqual(ctx.root._deferredApplyQueue.some(e => e.screenName === "DP-2"), false);
});

test("backend change before response cannot enqueue an alias migration", () => {
    const ctx = makeContext();
    ctx.root.videoPlaybackBackend = "dms";
    ctx.videoPlaybackBackend = "dms";
    ctx.root._videoBridgeBackendGeneration = 1;
    ctx.root._videoResolveCurrent = {
        screenName: "DP-1",
        videoId: "vid",
        applyAfterResolve: false,
        expectedPath: "",
        expectedPerMonitor: true,
        backendAtRequest: "skwd-paper",
        backendGeneration: 0,
        mode: "migrate",
    };
    ctx.root.videoResolveProcFinished(JSON.stringify({
        type: "video_bridge_resolved",
        video_path: "/library/clip.mp4",
        bridge_path: "/cache/master.jpg",
        master_bridge_dir: "/cache",
        poster_available: true,
        session_path: "/library/clip [vid-vid].jpg",
        session_path_is_alias: true,
        legacy_session_path: "",
    }));
    assert.strictEqual(ctx.root._deferredApplyQueue.length, 0);
    assert.strictEqual(ctx.applied.length, 0);
});

console.log(`\n${passes} passed, ${failures} failed`);
process.exit(failures === 0 ? 0 : 1);