// SPDX-License-Identifier: AGPL-3.0-only

using System.Windows;
using System.Windows.Controls;
using CouchSubs.App.Theme;

namespace CouchSubs.App.Controls;

/// <summary>
/// Satırı tam dolduran düğme sırası (Mac DSButtonRow): her düğme önce kendi yazısı kadar yer alır, kalan yer eşit paylaşılır;
/// eşit bölününce uzun ad ("Translate the Screen") kesiliyordu. Gizli düğmeler yer tutmaz. Hepsi sığmıyorsa aynı oranda
/// daralırlar.
/// </summary>
public sealed class ShareRow : Panel
{
    private static double Gap => Sp.V("s");
    private double[] wanted = [];

    protected override Size MeasureOverride(Size available)
    {
        wanted = new double[InternalChildren.Count];
        var height = 0.0;
        for (var i = 0; i < wanted.Length; i++)
        {
            var child = InternalChildren[i];
            child.Measure(new Size(double.PositiveInfinity, available.Height));
            wanted[i] = child.Visibility == Visibility.Collapsed ? 0 : child.DesiredSize.Width;
            height = Math.Max(height, child.DesiredSize.Height);
        }
        var natural = wanted.Sum() + Gap * Math.Max(0, Shown().Count - 1);
        if (double.IsInfinity(available.Width)) return new Size(natural, height);
        // Son genişliklerle yeniden ölçülür: sığmayan yazı o genişlikte kısalır.
        foreach (var (index, width) in Widths(available.Width)) InternalChildren[index].Measure(new Size(width, available.Height));
        return new Size(available.Width, height);
    }

    protected override Size ArrangeOverride(Size final)
    {
        var x = 0.0;
        foreach (var (index, width) in Widths(final.Width))
        {
            InternalChildren[index].Arrange(new Rect(x, 0, width, final.Height));
            x += width + Gap;
        }
        return final;
    }

    private List<int> Shown() => [.. Enumerable.Range(0, wanted.Length).Where(i => InternalChildren[i].Visibility != Visibility.Collapsed)];

    private List<(int Index, double Width)> Widths(double total)
    {
        var shown = Shown();
        if (shown.Count == 0) return [];
        var room = Math.Max(0, total - Gap * (shown.Count - 1));
        var sum = shown.Sum(i => wanted[i]);
        if (sum >= room) return [.. shown.Select(i => (i, sum > 0 ? room * wanted[i] / sum : 0))];
        return [.. shown.Select(i => (i, wanted[i] + (room - sum) / shown.Count))];
    }
}
