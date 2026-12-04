using Bastion.Server.Controllers;
using Bastion.Server.Data;

namespace Bastion.Server.Tests;

/// <summary>Welche Eintragstypen eine Browser-Erweiterung bekommt (ältere kennen GPG_KEY nicht und brechen sonst ab).</summary>
public class ItemTypeTests
{
    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData(" , ")]
    public void Ohne_Header_nur_die_urspruenglichen_Typen(string? header)
    {
        var types = ItemTypes.SupportedBy(header);
        Assert.Equal(ItemTypes.Legacy.ToHashSet(), types);
        Assert.DoesNotContain(ItemType.GPG_KEY, types);
    }

    [Fact]
    public void Neue_Erweiterung_bekommt_GPG()
    {
        var types = ItemTypes.SupportedBy("LOGIN,NOTE,CARD,BANK_ACCOUNT,SSH_KEY,API_KEY,GPG_KEY");
        Assert.Contains(ItemType.GPG_KEY, types);
        Assert.Equal(7, types.Count);
    }

    [Theory]
    [InlineData("GPG_KEY, UNKNOWN_TYPE")]
    [InlineData(" GPG_KEY ")]
    public void Unbekannte_Namen_und_Leerraum_werden_ignoriert(string header)
    {
        var types = ItemTypes.SupportedBy(header);
        Assert.Contains(ItemType.GPG_KEY, types);
        Assert.Equal(7, types.Count);
    }

    [Theory]
    [InlineData("6")]
    [InlineData("gpg_key")]
    [InlineData("99")]
    public void Zahlen_und_falsche_Schreibweise_zaehlen_nicht(string header)
    {
        Assert.DoesNotContain(ItemType.GPG_KEY, ItemTypes.SupportedBy(header));
    }

    [Fact]
    public void Jeder_Typ_ist_in_der_Liste_der_erlaubten_Werte()
    {
        Assert.Equal(Enum.GetNames<ItemType>().ToHashSet(), ItemTypes.All.ToHashSet());
    }
}
