// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Sahipsiz ek alan kutusu (#1385: GTA 6'da kitap kapandıktan sonra çevirisi dakikalarca TV'de kaldı). İzleyicinin bilmediği
/// kutuyu kimse kaldırmıyor, gönderici de 5 sn'de bir <c>keep</c> ile yenilediği için TV'nin 15 sn'lik ömrü hiç dolmuyordu.
/// Mac/iPhone OrphanRegionTests.swift ve Android OrphanRegionTest.kt aynı vakalar; takip yarışı ScreenPresenceTests'te.
/// </summary>
public class OrphanRegionTests
{
    private sealed class Reader : ITextReader
    {
        public List<TextLine> Lines { get; set; } = [];
        public string Read(Frame image) => string.Join('\n', Lines.Select(line => line.Text));
        public Reading ReadScreen(Frame image) => new(Lines);
        public Reading ReadLines(Frame image, bool deep) => new(Lines);
    }

    private sealed class Translator : ITextTranslator
    {
        public Action Before { get; set; } = () => { };
        public Task<string> TranslateAsync(string text, CancellationToken cancellationToken = default)
        {
            Before();
            return Task.FromResult("Çeviri: " + text.ToLowerInvariant());
        }
        public async Task<IReadOnlyList<string>> TranslateAllAsync(IReadOnlyList<string> texts, CancellationToken cancellationToken = default) =>
            await Task.WhenAll(texts.Select(text => TranslateAsync(text, cancellationToken)));
    }

    /// <summary>Kutuları tutan ama emniyeti (<see cref="IRegionSender.RetainRegions"/>) bilmeyen TV: kaldırmayı izleyicinin kendisi yapmalı.</summary>
    private sealed class Tv : IRegionSender
    {
        private readonly SortedDictionary<string, string> shown = new(StringComparer.Ordinal);
        public List<string> Shown { get { lock (shown) return [.. shown.Keys]; } }
        public void SendRegion(string id, string text, TextBox? box, double? lineHeight = null)
        {
            lock (shown)
                if (text.Length == 0) shown.Remove(id);
                else shown[id] = text;
        }
        public void ClearRegions() { lock (shown) shown.Clear(); }
    }

    private static readonly WatchedArea Auto = new("auto-1", ScreenTextDetector.AreaName, new CropRegion(0, 1, 0, 1)) { Auto = true };
    private static readonly WatchedArea Own = new("quest", "Quest", new CropRegion(0, 1, 0, 1));
    private static readonly string[] Rows = ["Resume the game", "Leave the city"];

    private static TextBox Row(int index) => new(20 / 400.0, (20 + 40 * index) / 300.0, 200 / 400.0, (50 + 40 * index) / 300.0);

    /// <summary>Koyu panelde iki satır, seçili satır ters renk (<see cref="DenseMenuTests"/> ile aynı çizim).</summary>
    private static Frame Menu(int selected)
    {
        var frame = Frame.Blank(400, 300);
        for (var y = 0; y < 300; y++)
            for (var x = 0; x < 400; x++)
            {
                var row = (y - 20) / 40;
                var inRow = y >= 20 && (y - 20) % 40 < 30 && row < Rows.Length && x is >= 20 and < 200;
                var chosen = inRow && row == selected;
                var ink = inRow && (y - 20) % 40 is >= 10 and < 20 && x % 6 < 2;
                byte value = chosen ? (ink ? (byte)20 : (byte)225) : ink ? (byte)235 : (byte)30;
                var p = y * frame.Stride + x * 4;
                frame.Pixels[p] = frame.Pixels[p + 1] = frame.Pixels[p + 2] = value;
            }
        return frame;
    }

    private static List<TextLine> Lines(params int[] indices) => [.. indices.Select(i => new TextLine(Rows[i], Row(i)))];

    /// <summary>Çeviri beklenirken telefon açıldı (alan bırakıldı): geç gelen çeviri çizilmez.</summary>
    [Fact]
    public async Task LateTranslationIsNotDrawnAfterThePhoneOpened()
    {
        var translator = new Translator();
        var tv = new Tv();
        var watcher = new RegionWatcher(new Reader { Lines = Lines(0, 1) }, translator, tv);
        translator.Before = watcher.ClearScreenText;
        for (var i = 0; i < 2; i++) await watcher.PassAsync(Menu(0), [Auto]);
        Assert.Empty(tv.Shown);
        // Telefon açıkken alan önerilmez; kapanınca yeniden okunur ve bu kez çizilir.
        translator.Before = () => { };
        await watcher.PassAsync(Menu(0), []);
        for (var i = 0; i < 2; i++) await watcher.PassAsync(Menu(0), [Auto]);
        Assert.Equal(["auto-1"], tv.Shown);
    }

    /// <summary>Seçim kaydında yerinde kalan satır yeni okumayı beklerken alan kalktı: kutusu da kalkar.</summary>
    [Fact]
    public async Task KeptRowsAreClearedWhenTheAreaIsDropped()
    {
        var reader = new Reader { Lines = Lines(0, 1) };
        var tv = new Tv();
        var log = new List<string>();
        var watcher = new RegionWatcher(reader, new Translator(), tv);
        watcher.Log = line => { lock (log) log.Add(line); };
        for (var i = 0; i < 2; i++) await watcher.PassAsync(Menu(0), [Own]);
        Assert.Equal(["quest"], tv.Shown);
        // Seçim çubuğu ikinci satıra indi, ilk satır o karede okunamadı: çevirileri yerinde kalır, bütün okuma doğrulanacak.
        reader.Lines = Lines(1);
        await watcher.PassAsync(Menu(1), [Own]);
        Assert.Contains(log, line => line.Contains("seçim kaydı") && line.Contains("yerinde kaldı"));
        Assert.Equal(["quest"], tv.Shown);
        await watcher.PassAsync(Menu(1), []);
        Assert.Empty(tv.Shown);
    }

    /// <summary>Emniyet: göndericide izleyicinin bilmediği kutu turun sonunda kalkar; bildiği kutu ve telefon kartı kalır.</summary>
    [Fact]
    public async Task BoxUnknownToTheWatcherIsRemovedAtTheEndOfThePass()
    {
        using var server = new SubtitleServer(0);
        var reader = new Reader { Lines = Lines(0, 1) };
        var log = new List<string>();
        var watcher = new RegionWatcher(reader, new Translator(), server);
        watcher.Log = line => { lock (log) log.Add(line); };
        var box = new TextBox(0.5, 0.5, 0.7, 0.6);
        server.SendRegion("game-phone", "Alo", box, 0.03);
        server.SendRegion("auto-9", "Eski çeviri", box, 0.03);
        for (var i = 0; i < 2; i++) await watcher.PassAsync(Menu(0), [Auto]);
        Assert.Equal(["auto-1", "game-phone"], server.LiveRegionIds);
        Assert.Single(log, line => line == "ek alan: sahipsiz kalan kutu kaldırıldı (auto-9)");
        // Oturum biterken izleyicinin hiç kutusu yoksa da sahipsiz kutu kalmaz.
        new RegionWatcher(reader, new Translator(), server).Reset();
        Assert.Equal(["game-phone"], server.LiveRegionIds);
    }

    /// <summary>Çizim ayarı değişince kilit gösterdiklerini unutuyor; alan sonra kalkınca kutusu da kalkar.</summary>
    [Fact]
    public async Task BoxIsRemovedAfterTheDrawingSettingChanged()
    {
        using var server = new SubtitleServer(0);
        var watcher = new RegionWatcher(new Reader { Lines = Lines(0, 1) }, new Translator(), server);
        for (var i = 0; i < 2; i++) await watcher.PassAsync(Menu(0), [Auto]);
        Assert.Equal(["auto-1"], server.LiveRegionIds);
        watcher.WritesBeside = !watcher.WritesBeside;
        await watcher.PassAsync(Menu(0), []);
        Assert.Empty(server.LiveRegionIds);
    }
}
