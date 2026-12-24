// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using CouchSubs.Core.LgTv;
using CouchSubs.RemotePlay;
using CouchSubs.Shell;

namespace CouchSubs.Shell.Tests;

/// <summary>Kurulumun son adımındaki Bağlantı Testi (Mac HomeIssueTests ve AppModelTests ile aynı kurallar): tik yalnız gerçekten
/// denenip olan satırda; olmayanda neden.</summary>
public sealed class ConnectionTestTests
{
    private static readonly RegisteredConsole Ps5 = new("192.168.1.253", "PS5-789", Enumerable.Repeat((byte)0x31, 16).ToArray(), Enumerable.Repeat((byte)2, 16).ToArray());

    private static (AppController Controller, FakeServices Services) Paired(SubtitleOutput output = SubtitleOutput.Computer, RegisteredConsole? console = null)
    {
        var services = new FakeServices();
        var store = new MemoryStore();
        store.Save(StoreKeys.AccountId, Enumerable.Repeat((byte)1, 8).ToArray());
        store.Save(StoreKeys.Console, console ?? Ps5);
        var controller = AppControllerTests.Make(services, store);
        controller.Settings = controller.Settings with { Output = output };
        controller.TestTvWait = TimeSpan.FromMilliseconds(300);
        return (controller, services);
    }

    [Fact]
    public void NothingIsTickedBeforeItIsTried()
    {
        Assert.Equal([TestMark.Current, TestMark.Todo, TestMark.Todo], new ConnectionTest().Marks);
        Assert.False(new ConnectionTest().Subtitle.Tried);
    }

    [Fact]
    public void OnlyPassedRowsAreTicked()
    {
        var test = new ConnectionTest { Picture = TestOutcome.Of("PS5 yanıt vermiyor."), Translation = TestOutcome.Passed };
        Assert.Equal([TestMark.Current, TestMark.Done, TestMark.Todo], test.Marks);
        test = new ConnectionTest { Picture = TestOutcome.Passed, Translation = TestOutcome.Passed, Subtitle = TestOutcome.Of("TV") };
        Assert.Equal([TestMark.Done, TestMark.Done, TestMark.Current], test.Marks);
        Assert.True(test.Subtitle.Tried);
        Assert.Equal([TestMark.Done, TestMark.Done, TestMark.Done], (test with { Subtitle = TestOutcome.Passed }).Marks);
    }

    /// Kayıtlı PS5 ve kurulu model tek başına tik almaz; test üçünü de dener.
    [Fact]
    public async Task EveryPartIsReallyTried()
    {
        var (controller, services) = Paired();
        Assert.Equal(new ConnectionTest(), controller.ConnectionTest);
        await controller.RunConnectionTestAsync();
        Assert.False(controller.TestingConnection);
        Assert.Equal([TestMark.Done, TestMark.Done, TestMark.Done], controller.ConnectionTest.Marks);
        Assert.Single(services.Translation.Translated);
        // Adım yeniden açılınca sonuçlar sıfırlanır.
        controller.ResetConnectionTest();
        Assert.Equal(new ConnectionTest(), controller.ConnectionTest);
        controller.Dispose();
    }

    /// Ağda yanıt veren başka bir PS5 kayıtlı PS5 sayılmaz; sonraki adımlar yine denenir.
    [Fact]
    public async Task SilentConsoleIsReportedAndTheRestIsStillTried()
    {
        var (controller, services) = Paired();
        services.Consoles.Clear();
        services.Consoles.Add(new ConsoleInfo("192.168.1.20", "PS5-111", true));
        await controller.RunConnectionTestAsync();
        Assert.Equal(TestPhase.Failed, controller.ConnectionTest.Picture.Phase);
        Assert.Equal("The PS5 is not answering. Make sure it is on and on the same network as this device.", controller.ConnectionTest.Picture.Reason);
        Assert.Equal([TestMark.Current, TestMark.Done, TestMark.Done], controller.ConnectionTest.Marks);
        controller.Dispose();
    }

    /// Dinlenme modundaki PS5 de yanıt verir: çeviri başlayınca uyandırılır.
    [Fact]
    public async Task RestingConsoleCounts()
    {
        var (controller, services) = Paired();
        services.Consoles.Clear();
        services.Consoles.Add(new ConsoleInfo("192.168.1.253", "PS5-789", false));
        await controller.RunConnectionTestAsync();
        Assert.Equal(TestOutcome.Passed, controller.ConnectionTest.Picture);
        controller.Dispose();
    }

    [Fact]
    public async Task ClosedGameWindowIsReported()
    {
        var (controller, services) = Paired();
        var target = new WindowCaptureTarget("obs64", "Projector - Source: PS5");
        controller.Settings = controller.Settings with { FrameSource = FrameSource.CaptureWindow, CaptureWindow = target };
        Assert.Equal("Game Window", controller.TestedSource.TitleKey);
        await controller.RunConnectionTestAsync();
        Assert.Equal("Waiting for the selected window: Projector - Source: PS5", controller.ConnectionTest.Picture.Reason);

        services.OpenWindows.Add(target with { ProcessName = "OBS64" });
        await controller.RunConnectionTestAsync();
        Assert.Equal(TestOutcome.Passed, controller.ConnectionTest.Picture);
        controller.Dispose();
    }

    [Fact]
    public async Task RemotePlayWindowMustBeOpen()
    {
        var (controller, services) = Paired();
        controller.Settings = controller.Settings with { FrameSource = FrameSource.RemotePlayWindow };
        await controller.RunConnectionTestAsync();
        Assert.StartsWith("Waiting for the Remote Play window.", controller.ConnectionTest.Picture.Reason);
        services.RemotePlayIsInstalled = false;
        await controller.RunConnectionTestAsync();
        Assert.StartsWith("The Remote Play app isn't installed", controller.ConnectionTest.Picture.Reason);
        services.RemotePlayIsInstalled = true;
        services.RunningRemotePlay = "chiaki-ng";
        await controller.RunConnectionTestAsync();
        Assert.Equal(TestOutcome.Passed, controller.ConnectionTest.Picture);
        controller.Dispose();
    }

    [Theory]
    [InlineData("F4", true, true)]
    [InlineData("F4", false, false)]
    [InlineData("F9", true, false)]
    public async Task XboxMustBeReachableWithRemotePlayOn(string id, bool streaming, bool passes)
    {
        var saved = new XboxConsole("F4", "Xbox", "XboxSeriesX", true);
        var services = new FakeServices { Xbox = new FakeXbox([saved with { Id = id, StreamingEnabled = streaming }]) };
        var store = new MemoryStore();
        store.Save(StoreKeys.ConsoleKind, GameConsoleKind.Xbox);
        store.Save(StoreKeys.XboxToken, "token");
        store.Save(StoreKeys.XboxConsole, saved);
        var controller = AppControllerTests.Make(services, store);
        controller.Settings = controller.Settings with { Output = SubtitleOutput.Computer };
        await controller.RunConnectionTestAsync();
        if (passes) Assert.Equal(TestOutcome.Passed, controller.ConnectionTest.Picture);
        else Assert.StartsWith("Can't reach your Xbox.", controller.ConnectionTest.Picture.Reason);
        controller.Dispose();
    }

    /// Model kurulu ama motor çeviremiyor: eskiden tik yeşildi.
    [Fact]
    public async Task BrokenFreeEngineIsReported()
    {
        var (controller, services) = Paired();
        services.Translation.TranslateError = new TranslatorException(TranslatorStatus.EngineFailed);
        await controller.RunConnectionTestAsync();
        Assert.StartsWith("The free translation engine could not start on this computer.", controller.ConnectionTest.Translation.Reason);
        Assert.Equal(TranslatorStatus.EngineFailed, controller.TranslatorStatus);

        services.Translation.TranslateError = new InvalidOperationException("boom");
        await controller.RunConnectionTestAsync();
        Assert.Equal("Something went wrong. Try again.", controller.ConnectionTest.Translation.Reason);
        Assert.False(controller.TestingConnection);
        controller.Dispose();
    }

    [Fact]
    public async Task MissingModelIsReported()
    {
        var (controller, services) = Paired();
        services.Translation.Installed = false;
        await controller.RunConnectionTestAsync();
        Assert.Equal("The free translation isn't downloaded yet.", controller.ConnectionTest.Translation.Reason);
        Assert.Empty(services.Translation.Translated);
        controller.Dispose();
    }

    /// Çevrimiçi motorda kayıtlı anahtara bakılmaz, hizmete sorulur.
    [Fact]
    public async Task OnlineEngineIsAskedForReal()
    {
        var (controller, services) = Paired();
        await controller.SetDeepLKeyAsync("key:fx");
        services.CheckedKeys.Clear();
        await controller.RunConnectionTestAsync();
        Assert.Equal(["key:fx"], services.CheckedKeys);
        Assert.Equal(TestOutcome.Passed, controller.ConnectionTest.Translation);

        services.KeyCheck = new OnlineKeyCheck(OnlineKeyState.QuotaExceeded);
        await controller.RunConnectionTestAsync();
        Assert.Contains("DeepL", controller.ConnectionTest.Translation.Reason);
        controller.Dispose();
    }

    [Fact]
    public async Task PackOnlyNeedsAnInstalledPack()
    {
        var (controller, services) = Paired();
        controller.Settings = controller.Settings with { GamePacks = true, PackOnlySubtitles = true };
        await controller.RunConnectionTestAsync();
        Assert.Equal("No game pack is installed.", controller.ConnectionTest.Translation.Reason);
        Assert.Empty(services.Translation.Translated);
        controller.Dispose();
    }

    /// TV uygulaması bağlanmadıysa altyazı satırı tik almaz ve deneme "gitti" sayılmaz.
    [Fact]
    public async Task SubtitleRowNeedsAConnectedTv()
    {
        var services = new FakeServices();
        var store = new MemoryStore();
        store.Save(StoreKeys.Tv, new LgTv("Samsung", "127.0.0.1", TvBrand.Samsung));
        store.Save(StoreKeys.TvKey, "samsung-token");
        var controller = AppControllerTests.Make(services, store);
        controller.TestTvWait = TimeSpan.FromMilliseconds(300);
        Assert.True(controller.ShowsOnTv);
        Assert.False(await controller.SendTestSubtitleAsync());
        await controller.RunConnectionTestAsync();
        Assert.Equal(AppController.TvDidNotConnect, controller.ConnectionTest.Subtitle.Reason);
        Assert.Equal("Not connected", controller.ConnectionTest.Picture.Reason);

        using var http = new HttpClient();
        using var tv = await http.GetAsync($"http://127.0.0.1:{controller.ServerPort}/events", HttpCompletionOption.ResponseHeadersRead);
        for (var i = 0; i < 100 && controller.TvClients == 0; i++) await Task.Delay(20);
        Assert.Equal(1, controller.TvClients);
        Assert.True(await controller.SendTestSubtitleAsync());
        await controller.RunConnectionTestAsync();
        Assert.Equal(TestOutcome.Passed, controller.ConnectionTest.Subtitle);
        controller.Dispose();
    }

    /// Altyazı iki yerde de gösterilecek ama TV eşli değil: yazı bilgisayarda görünür, TV beklenmez.
    [Fact]
    public async Task ComputerScreenIsEnoughWithoutAPairedTv()
    {
        var (controller, _) = Paired(SubtitleOutput.Both);
        Assert.True(await controller.SendTestSubtitleAsync());
        controller.Settings = controller.Settings with { Output = SubtitleOutput.Tv };
        Assert.False(await controller.SendTestSubtitleAsync());
        controller.Dispose();
    }
}

/// <summary>Ana ekranın "çeviri yok" uyarısı (Mac TranslatorGap testleri ile aynı).</summary>
public sealed class TranslatorGapTests
{
    [Fact]
    public void MissingModelIsShownAtOnceUnlessOnlyPacksAreUsed()
    {
        var gap = new TranslatorGap();
        Assert.True(gap.NeedsWarning(TranslatorStatus.NeedsDownload, packOnly: false, usesPacks: true));
        Assert.False(gap.NeedsWarning(TranslatorStatus.NeedsDownload, packOnly: true, usesPacks: true));
        Assert.False(gap.NeedsWarning(TranslatorStatus.Ready, packOnly: false, usesPacks: false));
    }

    [Theory]
    [InlineData(TranslatorStatus.EngineFailed)]
    [InlineData(TranslatorStatus.Unsupported)]
    public void BrokenEngineWaitsForUntranslatedLinesWhilePacksWork(TranslatorStatus status)
    {
        var gap = new TranslatorGap();
        Assert.True(gap.NeedsWarning(status, packOnly: false, usesPacks: false));
        Assert.False(gap.NeedsWarning(status, packOnly: false, usesPacks: true));
        for (var i = 1; i < TranslatorGap.Limit; i++) gap.LineFailed();
        Assert.False(gap.NeedsWarning(status, packOnly: false, usesPacks: true));
        gap.LineFailed();
        Assert.True(gap.NeedsWarning(status, packOnly: false, usesPacks: true));
        Assert.False(gap.NeedsWarning(status, packOnly: true, usesPacks: true));
        gap.Reset();
        Assert.False(gap.NeedsWarning(status, packOnly: false, usesPacks: true));
    }

    [Fact]
    public void FreeEngineProblemIsNotBlamedWhileAnOnlineEngineIsActive()
    {
        Assert.Equal(TranslatorStatus.Ready, TranslatorGap.After(null, onlineActive: false));
        Assert.Equal(TranslatorStatus.EngineFailed, TranslatorGap.After(TranslatorStatus.EngineFailed, onlineActive: false));
        Assert.Equal(TranslatorStatus.Ready, TranslatorGap.After(TranslatorStatus.EngineFailed, onlineActive: true));
        Assert.Equal(TranslatorStatus.NeedsDownload, TranslatorGap.After(TranslatorStatus.NeedsDownload, onlineActive: true));
    }

    /// Motor açılamadı ama oyunun paketi var: uyarı ancak paketten gelmeyen satırlar çevrilemeyince.
    [Fact]
    public async Task HomeDoesNotWarnWhilePacksTranslate()
    {
        var directory = Directory.CreateTempSubdirectory("couchsubs-paket-");
        try
        {
            File.WriteAllText(Path.Combine(directory.FullName, "test.json"), JsonSerializer.Serialize(new
            {
                format = 1, id = "test", title = "Test Game", entries = new Dictionary<string, string> { [PackKey.Key("Hold the gate")!] = "Kapıyı tutun." },
            }));
            var services = new FakeServices { GamePacks = new GamePackLibrary(null, directory.FullName) };
            var controller = AppControllerTests.Make(services);
            controller.Settings = controller.Settings with { GamePacks = true };
            await controller.ReloadGamePacks();
            services.Translation.Fail();
            Assert.Equal(TranslatorStatus.EngineFailed, controller.TranslatorStatus);
            Assert.False(controller.TranslatorNeedsWarning);
            controller.Settings = controller.Settings with { GamePacks = false };
            Assert.True(controller.TranslatorNeedsWarning);
            Assert.False(controller.FreeTranslationWorks);
            controller.Dispose();
        }
        finally { directory.Delete(recursive: true); }
    }
}

/// <summary>Geçmiş'teki gün başlıkları.</summary>
public sealed class HistoryDayTests
{
    private static readonly DateOnly Today = new(2026, 12, 24);

    [Theory]
    [InlineData("tr", 0, "Bugün")]
    [InlineData("tr", -1, "Dün")]
    [InlineData("tr", -21, "3 Aralık 2026 Perşembe")]
    [InlineData("en", 0, "Today")]
    [InlineData("en", -1, "Yesterday")]
    public void DaysAreNamedInTheAppLanguage(string language, int offset, string expected) =>
        Assert.Equal(expected, HistoryDay.Title(Today.AddDays(offset), Today, Localizer.ForLanguage(language)));

    [Fact]
    public void OlderDaysShowTheYearInEnglishToo()
    {
        var title = HistoryDay.Title(new DateOnly(2025, 12, 3), Today, Localizer.ForLanguage("en"));
        Assert.Contains("December", title);
        Assert.Contains("2025", title);
    }
}

/// <summary>Uygulama kapanırken PS5 oturumunun kapanması beklenir (Mac StreamSession.stopAndWait).</summary>
public sealed class SessionCloseTests
{
    private static async Task<(AppController Controller, FakeStream Stream)> Running(TaskCompletionSource closing)
    {
        var services = new FakeServices();
        var controller = AppControllerTests.Make(services);
        controller.Settings = controller.Settings with { FrameSource = FrameSource.RemotePlayWindow, Output = SubtitleOutput.Computer };
        await controller.StartAsync();
        var stream = Assert.Single(services.Streams);
        stream.Closing = closing;
        return (controller, stream);
    }

    [Fact]
    public async Task ExitWaitsForTheSessionToClose()
    {
        var closing = new TaskCompletionSource();
        var (controller, stream) = await Running(closing);
        var exit = Task.Run(controller.Dispose);
        await Task.Delay(300);
        Assert.False(exit.IsCompleted);
        Assert.True(stream.Disposed);
        closing.SetResult();
        await exit.WaitAsync(TimeSpan.FromSeconds(5));
    }

    /// Çeviri durdurulup hemen çıkılırsa da beklenir.
    [Fact]
    public async Task ExitRightAfterStopWaitsToo()
    {
        var closing = new TaskCompletionSource();
        var (controller, _) = await Running(closing);
        controller.Stop();
        var exit = Task.Run(controller.Dispose);
        await Task.Delay(300);
        Assert.False(exit.IsCompleted);
        closing.SetResult();
        await exit.WaitAsync(TimeSpan.FromSeconds(5));
    }

    /// Yanıt vermeyen konsol kapanışı kilitlemez.
    [Fact]
    public async Task ExitDoesNotHangOnASilentConsole()
    {
        var (controller, _) = await Running(new TaskCompletionSource());
        await Task.Run(controller.Dispose).WaitAsync(AppController.SessionCloseLimit + TimeSpan.FromSeconds(8));
    }
}
