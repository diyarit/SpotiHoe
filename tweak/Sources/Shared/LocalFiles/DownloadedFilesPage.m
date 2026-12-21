#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "DownloadedFilesPage.h"

static NSSet<NSString *> *audioExtensions(void) {
    static NSSet<NSString *> *extensions;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        extensions = [NSSet setWithArray:@[@"mp3", @"m4a", @"flac", @"wav", @"aiff", @"aif", @"alac", @"caf", @"ogg", @"opus", @"aac"]];
    });
    return extensions;
}

static NSString *fileSizeText(unsigned long long bytes) {
    if (bytes >= 1000000000ull) return [NSString stringWithFormat:@"%.2f GB", bytes / 1e9];
    if (bytes >= 1000000ull) return [NSString stringWithFormat:@"%.1f MB", bytes / 1e6];
    if (bytes >= 1000ull) return [NSString stringWithFormat:@"%.0f KB", bytes / 1e3];
    return [NSString stringWithFormat:@"%llu B", bytes];
}

static NSArray<NSDictionary *> *audioFilesInDirectory(NSString *directory) {
    NSMutableArray<NSDictionary *> *files = [NSMutableArray array];
    NSDirectoryEnumerator<NSString *> *walker = [NSFileManager.defaultManager enumeratorAtPath:directory];
    for (NSString *relative in walker) {
        NSString *name = relative.lastPathComponent;
        NSString *path = [directory stringByAppendingPathComponent:relative];
        NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
        if (!attributes) continue;
        BOOL isDirectory = [attributes.fileType isEqualToString:NSFileTypeDirectory];
        if ([name hasPrefix:@"."]) {
            if (isDirectory) [walker skipDescendants];
            continue;
        }
        if (isDirectory || ![audioExtensions() containsObject:name.pathExtension.lowercaseString]) continue;
        [files addObject:@{@"name": name, @"relative": relative, @"path": path, @"bytes": @(attributes.fileSize)}];
    }
    [files sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"relative"] localizedCaseInsensitiveCompare:b[@"relative"]];
    }];
    return files;
}

static void shareFileURL(NSURL *url) {
    UIViewController *top = SGTopController();
    if (!top || top.presentedViewController) return;
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = top.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 1, 1);
    [top presentViewController:sheet animated:YES completion:nil];
}

static void exportFolder(NSString *directory) {
    UIViewController *top = SGTopController();
    if (!top || top.presentedViewController) return;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForExportingURLs:@[[NSURL fileURLWithPath:directory isDirectory:YES]] asCopy:YES];
    picker.allowsMultipleSelection = NO;
    [top presentViewController:picker animated:YES completion:nil];
}

static NSString *documentsFolder(NSString *name) {
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [documents stringByAppendingPathComponent:name];
}

static SGModSection *folderSection(NSString *title, NSString *directory, NSArray<NSDictionary *> *files, NSString *footer, NSString *emptyDetail) {
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    NSString *detail = files.count == 0 ? SGL(@"settings.downloaded_files.export.none", @"No audio files yet")
        : files.count == 1 ? SGL(@"settings.downloaded_files.export.one", @"Save 1 file to Files")
        : [NSString stringWithFormat:SGL(@"settings.downloaded_files.export.many", @"Save %lu files to Files"), (unsigned long)files.count];
    SGModRow *export = SGWithSymbol(SGActionRow([NSString stringWithFormat:SGL(@"settings.downloaded_files.export.title", @"Export %@ folder"), title], detail, files.count ? ^{
        exportFolder(directory);
    } : nil), @"square.and.arrow.up");
    [rows addObject:export];
    if (!files.count) {
        [rows addObject:SGWithSymbol(SGActionRow(SGL(@"settings.downloaded_files.empty", @"No files yet"), emptyDetail, nil), @"music.note")];
    }
    for (NSDictionary *file in files) {
        NSString *relative = file[@"relative"];
        NSString *folder = relative.stringByDeletingLastPathComponent;
        unsigned long long bytes = [file[@"bytes"] unsignedLongLongValue];
        NSString *line = folder.length ? [NSString stringWithFormat:@"%@ · %@", folder, fileSizeText(bytes)] : fileSizeText(bytes);
        NSURL *url = [NSURL fileURLWithPath:file[@"path"]];
        [rows addObject:SGWithSymbol(SGActionRow(file[@"name"], line, ^{ shareFileURL(url); }), @"music.note")];
    }
    return SGNotedSection(title, rows, footer);
}

UIViewController *SGDownloadedFilesPage(void) {
    NSString *pixieDirectory = documentsFolder(@"Pixie Exports");
    NSString *losslessDirectory = documentsFolder(@"Lossless");
    NSArray<NSDictionary *> *pixieFiles = audioFilesInDirectory(pixieDirectory);
    NSArray<NSDictionary *> *losslessFiles = audioFilesInDirectory(losslessDirectory);
    SGModSection *pixie = folderSection(@"Pixie Exports", pixieDirectory, pixieFiles,
        SGL(@"settings.downloaded_files.pixie.footer", @"Exports saved by Pixie, in Documents/Pixie Exports."),
        SGL(@"settings.downloaded_files.pixie.empty", @"Pixie exports and downloaded songs appear here"));
    SGModSection *lossless = folderSection(@"Lossless", losslessDirectory, losslessFiles,
        SGL(@"settings.downloaded_files.lossless.footer", @"Lossless downloads, in Documents/Lossless."),
        SGL(@"settings.downloaded_files.lossless.empty", @"Lossless downloads appear here"));
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.downloaded_files.title", @"Downloaded files")
        intro:SGL(@"settings.downloaded_files.intro", @"Songs Pixie downloads and lossless downloads are kept inside Spotify's folder. Tap a song to share it or save it to Files; each section can export its whole folder.")
        sections:@[pixie, lossless]
        footer:SGL(@"settings.downloaded_files.footer", @"The same folders appear in the Files app under On My iPhone › Spotify. Export copies a folder to the place you pick in Files.")];
}
