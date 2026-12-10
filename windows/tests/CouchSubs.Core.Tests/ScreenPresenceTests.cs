// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Ekran yazısı çevirisinin takibi (<see cref="ScreenPresence"/>): özgün yazı kalkınca çeviri aynı karede kalkar, titreme yok.
/// Ortak deneme dosyası core/Tests/CouchSubsCoreTests/Fixtures/screen-presence.json (Mac ScreenPresenceTests.swift ve Android
/// ScreenPresenceTest.kt aynı vakalar).
/// </summary>
public class ScreenPresenceTests
{
    private static ScreenTranslation.Item Item(string source, bool tracked, double left = 0.1) =>
        new(source, "TR " + source, new TextBox(left, 0.1, left + 0.2, 0.15), 0.04)
        {
            Style = new PhoneTextStyle("#1E1E1E", "#E6E6E6"),
            Look = new TextLook(false, false, "left", true, true),
            Bubble = !tracked,
        };

    [Fact]
    public void SharedPresenceVectors()
    {
        using var document = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("screen-presence.json")));
        foreach (var vector in document.RootElement.GetProperty("cases").EnumerateArray())
        {
            var name = vector.GetProperty("name").GetString();
            var items = vector.GetProperty("items").EnumerateArray()
                .Select((entry, i) => Item(entry.GetProperty("source").GetString()!, entry.GetProperty("tracked").GetBoolean(), 0.1 + (0.25 * i)))
                .ToList();
            var presence = new ScreenPresence();
            var oneShot = vector.TryGetProperty("oneShot", out var shot) ? shot.GetInt32() : 0;
            var f = 0;
            foreach (var frame in vector.GetProperty("frames").EnumerateArray())
            {
                var patches = frame.GetProperty("patches").EnumerateArray().ToList();
                var got = presence.Visible(items, box =>
                {
                    var patch = patches[items.FindIndex(item => item.Box == box)];
                    return patch.ValueKind == JsonValueKind.Null ? null : [.. patch.EnumerateArray().Select(v => v.GetInt32())];
                }, oneShot);
                var expect = frame.GetProperty("expect").EnumerateArray().Select(v => v.GetBoolean()).ToList();
                Assert.True(expect.SequenceEqual(got), $"{name} #{f}");
                f++;
            }
        }
    }

    private static readonly int[] Text = [.. Enumerable.Range(0, ScreenPresence.Cols * ScreenPresence.Rows).Select(i => i % 5 == 0 ? 230 : 30)];
    private static readonly int[] Other = [.. Enumerable.Range(0, ScreenPresence.Cols * ScreenPresence.Rows).Select(i => i % 7 < 2 ? 230 : 30)];
    private static readonly int[] Flat = [.. Enumerable.Repeat(30, ScreenPresence.Cols * ScreenPresence.Rows)];

    /// <summary>
    /// Sunucu: "Ekranı çevir" öğeleri tek öğenin izi kaçınca kalkmaz (çoğu yerinde); çoğunluk ~1 sn bozuk kalınca bozuk olanlar
    /// aynı karede düşer, geri gelince döner (CS-K8SY6V). Günlük satırı nedeni taşır (Mac/Android ile aynı vaka).
    /// </summary>
    [Fact]
    public void ServerDropsScreenTranslationsOnlyWithTheMajority()
    {
        var lines = new List<string>();
        using var server = new SubtitleServer(0);
        server.PresenceDrops = new DropLog(sink: lines.Add);
        var events = new List<IReadOnlyList<ScreenTranslation.Item>>();
        server.EventSent += e => { if (e.Kind == SubtitleEventKind.Screen && e.Blocks is { } items) events.Add(items); };
        ScreenTranslation.Item[] items = [Item("MAP", true), Item("BRIEF", true, 0.4), Item("EXIT", true, 0.7)];
        server.SendScreen(items, 10_000);
        server.Observe(_ => Text);
        Assert.Single(events);
        // Yalnız MAP'in izi kaçtı (karanlıkta düz): kalmaz.
        for (var i = 0; i < 8; i++) server.Observe(box => box.Left < 0.3 ? Flat : Text);
        Assert.Single(events);
        // MAP ve BRIEF bozuk: dördüncü karede hâlâ yerinde, beşinci karede ikisi birlikte kalkar.
        for (var i = 0; i < 4; i++) server.Observe(box => box.Left < 0.6 ? Other : Text);
        Assert.Single(events);
        server.Observe(box => box.Left < 0.6 ? Other : Text);
        Assert.Equal(["EXIT"], events[^1].Select(i => i.Source));
        Assert.Contains(lines, line => line.Contains("çoğunluk 2/3, 5 kare; ilinti") && line.Contains("iz sapması"));
        // Aynı çeviriler yeniden gönderilse de kalkan öğe dönmez; yazı geri gelince döner.
        server.SendScreen(items, 10_000);
        Assert.Equal(["EXIT"], events[^1].Select(i => i.Source));
        server.Observe(_ => Text);
        server.Observe(_ => Text);
        Assert.Equal(["MAP", "BRIEF", "EXIT"], events[^1].Select(i => i.Source));
    }

    /// <summary>
    /// Bütün "Ekranı çevir" öğeleri kalkınca çeviri biter: <see cref="SubtitleServer.ScreenGone"/> bir kez gelir, yazı geri
    /// gelse de eski çeviri dönmez (CS-K8SY6V).
    /// </summary>
    [Fact]
    public void ServerEndsScreenTranslationWhenEveryItemLeft()
    {
        using var server = new SubtitleServer(0);
        var events = new List<IReadOnlyList<ScreenTranslation.Item>>();
        var gone = 0;
        server.EventSent += e => { if (e.Kind == SubtitleEventKind.Screen && e.Blocks is { } items) events.Add(items); };
        server.ScreenGone += () => gone++;
        server.SendScreen([Item("MAP", true), Item("BRIEF", true, 0.4)], 10_000);
        server.Observe(_ => Text);
        for (var i = 0; i < ScreenPresence.OneShotSettleFrames; i++) server.Observe(_ => Other);
        Assert.Empty(events[^1]);
        Assert.Equal(1, gone);
        for (var i = 0; i < 4; i++) server.Observe(_ => Text);
        Assert.Empty(events[^1]);
        Assert.Equal(1, gone);
    }

    /// <summary>Ek alan blokları (otomatik ekran yazısı) eskisi gibi: yazı kalkınca aynı karede düşer.</summary>
    [Fact]
    public void ServerDropsRegionBlockOnTheSameFrame()
    {
        using var server = new SubtitleServer(0);
        var regions = new List<IReadOnlyList<ScreenTranslation.Item>>();
        server.EventSent += e => { if (e.Kind == SubtitleEventKind.Region && e.Blocks is { } items) regions.Add(items); };
        server.SendRegion("auto-1", "TR", null, null, null, [Item("MAP", true), Item("BRIEF", true, 0.4)]);
        server.Observe(_ => Text);
        server.Observe(box => box.Left < 0.3 ? Flat : Text);
        Assert.Equal(["BRIEF"], regions[^1].Select(i => i.Source));
    }

    [Fact]
    public void NoteFormat()
    {
        Assert.Equal("çoğunluk 2/3, 5 kare; ilinti 0,12, iz sapması 3,4", ScreenPresence.Note("çoğunluk 2/3, 5 kare", 0.123, 3.44));
        Assert.Equal("ilinti yok, iz sapması 0,0", ScreenPresence.Note(null, null, 0));
    }

    /// <summary>Hücrenin izi ortalamadır: orta pikseli ıskalayan ince yazı da izde görünür (Android aynı).</summary>
    [Fact]
    public void CellAveragesTheWholeCell()
    {
        // 10x4 hücre, yalnız ilk sütun parlak: orta piksel karanlık, ortalama değil.
        var value = ScreenPresence.Cell(0, 0, 10, 4, 100, 100, (x, _) => x == 0 ? 230 : 30);
        Assert.InRange(value, 40, 60);
    }

    /// <summary>
    /// #1182: çeviri kaldırıldı, takip o sırada değişikliği hesaplamıştı. Kaldırılan çeviri takipten TV'ye yeniden
    /// gönderilmez (Android ScreenPresenceTest ile aynı vaka).
    /// </summary>
    [Fact]
    public void ClearedTranslationIsNotRedrawnByPresence()
    {
        using var server = new SubtitleServer(0);
        var kinds = new List<SubtitleEventKind>();
        server.EventSent += e => kinds.Add(e.Kind);
        ScreenTranslation.Item[] items = [Item("MAP", true), Item("BRIEF", true, 0.4)];
        server.SendScreen(items, 10_000);
        var text = Enumerable.Range(0, ScreenPresence.Cols * ScreenPresence.Rows).Select(i => i % 5 == 0 ? 230 : 30).ToArray();
        var flat = Enumerable.Repeat(30, text.Length).ToArray();
        server.Observe(_ => text);
        // Takip bu karede MAP'in kalktığını görürken çeviri kaldırılıyor.
        server.Observe(box =>
        {
            if (box.Left >= 0.3) return text;
            server.ClearScreen();
            return flat;
        });
        Assert.Equal(SubtitleEventKind.ScreenClear, kinds[^1]);
        server.Observe(_ => text);
        server.Observe(_ => text);
        Assert.Equal(SubtitleEventKind.ScreenClear, kinds[^1]);
    }
}
