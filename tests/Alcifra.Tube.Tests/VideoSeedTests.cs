using Alcifra.Tube.Module;

namespace Alcifra.Tube.Tests;

// A video's Thumbnail names only a Video Thumbnail (ABI 2.1, core ADR 1068, core #2214): the core refuses any other target,
// and the clients' picker offers only thumbnails, with "From a file" filing a new one beside the video.
public class VideoSeedTests
{
    [Fact]
    public void The_thumbnail_field_accepts_only_a_video_thumbnail()
    {
        var thumbnail = Video.Mask.Fields.Single(f => f.Name == Video.Thumbnail);

        Assert.Equal("DocumentReference", thumbnail.DataType);
        Assert.Equal([VideoThumbnail.MaskId], thumbnail.AcceptedMasks);
    }

    // The core seeds ONLY the masks a module declares (core ModuleMaskSeeder / ModuleMaskBackfill): a mask a channel
    // admits or a reference field accepts, but the module never declares, is seeded in no tenant and the filing is
    // refused with "No mask named 'Video Subtitle' is visible to this caller" — the captions of every film were
    // skipped that way (#364).
    [Fact]
    public void The_module_declares_every_mask_it_admits_or_accepts()
    {
        var module = new TubeModule();
        var declared = module.Masks.Select(m => m.MaskId).ToHashSet();

        Assert.Contains(VideoSubtitle.Mask, module.Masks);

        var referenced = module.Masks
            .SelectMany(m => (m.AdmittedChildren ?? [])
                .Concat(m.AllowedParents ?? [])
                .Concat(m.Fields.SelectMany(f => f.AcceptedMasks ?? [])))
            .ToHashSet();
        Assert.All(referenced, id => Assert.Contains(id, declared));
    }
}
