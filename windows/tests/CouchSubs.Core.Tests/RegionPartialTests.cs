// SPDX-License-Identifier: AGPL-3.0-only

namespace CouchSubs.Core.Tests;

/// <summary>
/// Kartta/menüde bir parça çevrilemeyince paketten ve sözlükten gelenler çizilir, çevrilemeyenin İngilizcesi örtülmez;
/// eksik parça artan aralıkla yeniden istenir (Mac/iPhone: RegionPartialTests.swift, Android: RegionPartialTest.kt).
/// </summary>
public class RegionPartialTests
{
    private sealed class Reader : ITextReader
    {
        public List<TextLine> Lines { get; set; } = [];
        public string Read(Frame image) => string.Join('\n', Lines.Select(line => line.Text));
        public Reading ReadLines(Frame image, bool deep) => new(Lines);
    }

    /// <summary>Parçaları tek tek çeviren motor (DeepL, cihazdaki çeviri).</summary>
    private sealed class Translator : ITextTranslator
    {
        public List<string> Calls { get; } = [];
        /// <summary>Bu yazılar çevrilemez; null ise hiçbiri.</summary>
        public Func<string, bool>? Fails { get; set; }
        public bool Hangs { get; set; }

        public Task<string> TranslateAsync(string text, CancellationToken cancellationToken = default)
        {
            lock (Calls) Calls.Add(text);
            if (Hangs) return new TaskCompletionSource<string>().Task;
            if (Fails?.Invoke(text) == true) return Task.FromException<string>(new InvalidOperationException("motor kapalı"));
            return Task.FromResult("TR: " + text);
        }

        public Task<Exception?> TranslatePartsAsync(IReadOnlyList<string> texts, Action<int, string> arrived, CancellationToken cancellationToken = default) =>
            TranslationParts.OneByOneAsync(this, texts, arrived, cancellationToken);
    }

    private sealed class Server : IRegionSender
    {
        /// <summary>Her gönderimde çizilen blokların çevirisi, " + " ile birleşik.</summary>
        public List<string> Drawn { get; } = [];
        public void SendRegion(string id, string text, TextBox? box, double? lineHeight = null) => SendRegion(id, text, box, lineHeight, null, null);
        public void SendRegion(string id, string text, TextBox? box, double? lineHeight, IReadOnlyList<IconPlacement>? icons,
                               IReadOnlyList<ScreenTranslation.Item>? blocks)
        {
            lock (Drawn) Drawn.Add(string.Join(" + ", blocks?.Select(block => block.Translation) ?? []));
        }
        public void ClearRegions() { }
    }

    private static readonly WatchedArea Own = new("q", "Quest", ExtraAreaPreset.Quest.Region());
    private static readonly WatchedArea Auto = new("auto-1", ScreenTextDetector.AreaName, new CropRegion(0.02, 0.4, 0.02, 0.4)) { Auto = true };

    /// <summary>Üst satır pakette, alt satır değil.</summary>
    private readonly Reader reader = new()
    {
        Lines = [new TextLine("Go to the barn", new TextBox(0.1, 0.1, 0.6, 0.2)),
                 new TextLine("Find the blacksmith", new TextBox(0.1, 0.6, 0.7, 0.7))],
    };
    private readonly Translator translator = new();
    private readonly Server server = new();
    private long time;

    private static WatchedArea Area(string id) => id == Own.Id ? Own : Auto;

    private static Frame Image()
    {
        var frame = Frame.Blank(320, 180);
        Array.Fill(frame.Pixels, (byte)10);
        return frame;
    }

    private RegionWatcher Watcher(bool pack = true)
    {
        var watcher = new RegionWatcher(reader, translator, server, clock: () => time);
        if (pack) watcher.PackLookup = text => text == "Go to the barn" ? new PackMatch("Ahıra git", []) : null;
        return watcher;
    }

    private static async Task Pass(RegionWatcher watcher, WatchedArea area, int count = 1)
    {
        for (var i = 0; i < count; i++) await watcher.PassAsync(Image(), [area]);
    }

    [Fact]
    public void RetryDelayGrowsToOneMinute() =>
        Assert.Equal([5_000, 10_000, 20_000, 40_000, 60_000, 60_000, 60_000], Enumerable.Range(1, 7).Select(RegionWatcher.PartialRetry));

    [Theory]
    [InlineData("q")]
    [InlineData("auto-1")]
    public async Task ReadyPartsAreDrawnAndTheMissingOneIsRetriedWithBackoff(string id)
    {
        translator.Fails = _ => true;
        var watcher = Watcher();
        List<string> logs = [];
        watcher.Log = logs.Add;
        await Pass(watcher, Area(id), 2);
        Assert.Equal(["Ahıra git"], server.Drawn);
        Assert.Equal(["Find the blacksmith"], translator.Calls);
        Assert.Single(logs, line => line.Contains("1 parça çevrilemedi"));
        // Beş dakika boyunca motor kapalı: istek 5, 15, 35, 75, 135, 195, 255. saniyelerde, kart yeniden gönderilmez.
        List<long> asked = [];
        while (time < 300_000)
        {
            time += 1_000;
            var before = translator.Calls.Count;
            await Pass(watcher, Area(id));
            if (translator.Calls.Count > before) asked.Add(time / 1_000);
        }
        Assert.Equal([5L, 15, 35, 75, 135, 195, 255], asked);
        Assert.Equal(["Ahıra git"], server.Drawn);
        // Motor düzelince ilk denemede kart tamamlanır, sonra yeniden sorulmaz.
        translator.Fails = null;
        var calls = translator.Calls.Count;
        for (var i = 0; i < 90; i++)
        {
            time += 1_000;
            await Pass(watcher, Area(id));
        }
        Assert.Equal(calls + 1, translator.Calls.Count);
        Assert.Equal(["Ahıra git", "Ahıra git + TR: Find the blacksmith"], server.Drawn);
    }

    /// <summary>Motorun çevirdiği parça da korunur; yeniden denemede yalnız eksik parça istenir.</summary>
    [Theory]
    [InlineData("q")]
    [InlineData("auto-1")]
    public async Task PartsFromTheEngineAreKept(string id)
    {
        translator.Fails = text => text == "Find the blacksmith";
        var watcher = Watcher(pack: false);
        await Pass(watcher, Area(id), 2);
        Assert.Equal(["TR: Go to the barn"], server.Drawn);
        translator.Fails = null;
        time += 5_000;
        await Pass(watcher, Area(id));
        Assert.Equal("TR: Go to the barn + TR: Find the blacksmith", server.Drawn[^1]);
        Assert.Equal(["Go to the barn", "Find the blacksmith", "Find the blacksmith"], translator.Calls);
    }

    /// <summary>Hazır parçası olmayan kart eskisi gibi: hiçbir şey çizilmez, her turda yeniden denenir.</summary>
    [Fact]
    public async Task CardWithoutReadyPartsKeepsTheOldBehaviour()
    {
        translator.Fails = _ => true;
        var watcher = Watcher(pack: false);
        await Pass(watcher, Own, 4);
        Assert.Empty(server.Drawn);
        Assert.True(translator.Calls.Count >= 3);
        translator.Fails = null;
        await Pass(watcher, Own);
        Assert.Equal(["TR: Go to the barn + TR: Find the blacksmith"], server.Drawn);
    }

    /// <summary>Süresinde yanıt vermeyen motor da hazır parçaları bekletmez.</summary>
    [Fact]
    public async Task TimeoutDrawsReadyParts()
    {
        translator.Hangs = true;
        var watcher = Watcher();
        watcher.TranslationTimeoutMs = 100;
        await Pass(watcher, Own, 2);
        Assert.Equal(["Ahıra git"], server.Drawn);
        translator.Hangs = false;
        time += 5_000;
        await Pass(watcher, Own);
        Assert.Equal("Ahıra git + TR: Find the blacksmith", server.Drawn[^1]);
    }
}
