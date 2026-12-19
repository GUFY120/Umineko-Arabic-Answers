using System;

public static class RestoreCreditsBackground
{
    public static void FillBytes(byte[] buffer, byte value)
    {
        for (int i = 0; i < buffer.Length; i++) buffer[i] = value;
    }

    public static void RestoreTextRegion(byte[] image, byte[] alternate, int width, int height, int stride,
        int left, int top, int right, int bottom, int radius, bool darkInk)
    {
        RestoreTextRegionImpl(image, alternate, width, height, stride, left, top, right, bottom, radius, darkInk, false, false);
    }

    public static void CleanQuiz(byte[] image, byte[] alternate, int width, int height, int stride)
    {
        if (width != 1920 || height != 1080) throw new ArgumentException("Unexpected quiz dimensions");
        RestoreTextRegionImpl(image, alternate, width, height, stride, 610, 118, 1360, 195, 4, true, false, true);
        RestoreTextRegionImpl(image, alternate, width, height, stride, 610, 195, 1810, 950, 4, true, false, true);
        RestoreTextRegionImpl(image, alternate, width, height, stride, 1392, 67, 1635, 145, 4, true, false, true);
        RestoreTextRegionImpl(image, alternate, width, height, stride, 48, 105, 273, 175, 4, false, true, false);
    }

    private static void RestoreTextRegionImpl(byte[] image, byte[] alternate, int width, int height, int stride,
        int left, int top, int right, int bottom, int radius, bool darkInk, bool neutralWhite, bool quizDark)
    {
        if (left < 0 || top < 0 || right > width || bottom > height || left >= right || top >= bottom)
            throw new ArgumentOutOfRangeException("Text region is outside the image");
        if (alternate.Length != image.Length)
            throw new ArgumentException("Reference image dimensions differ");
        int regionWidth = right - left, regionHeight = bottom - top;
        var mask = TextMask(image, stride, left, top, regionWidth, regionHeight, radius, darkInk, neutralWhite, quizDark);
        var alternateMask = TextMask(alternate, stride, left, top, regionWidth, regionHeight, radius, darkInk, neutralWhite, quizDark);
        for (int y = 0; y < regionHeight; y++)
        {
            for (int x = 0; x < regionWidth; x++)
            {
                int i = y * regionWidth + x;
                if (!mask[i] || alternateMask[i]) continue;
                int offset = (top + y) * stride + (left + x) * 3;
                Array.Copy(alternate, offset, image, offset, 3);
                mask[i] = false;
            }
        }
        // The remaining intersections use the closest clear texture on both axes.
        for (int y = 0; y < regionHeight; y++)
        {
            int x = 0;
            while (x < regionWidth)
            {
                if (!mask[y * regionWidth + x]) { x++; continue; }
                int before = x - 1;
                while (x < regionWidth && mask[y * regionWidth + x]) x++;
                int after = x;
                for (int col = before + 1; col < after; col++)
                {
                    int above = y - 1, below = y + 1;
                    while (above >= 0 && mask[above * regionWidth + col]) above--;
                    while (below < regionHeight && mask[below * regionWidth + col]) below++;
                    int target = (top + y) * stride + (left + col) * 3;
                    int horizontalSpan = after - before, verticalSpan = below - above;
                    for (int c = 0; c < 3; c++)
                    {
                        int h = Interpolate(image, (top + y) * stride, 3, c, left + before, left + after, left + col, 0, width);
                        int v = Interpolate(image, (left + col) * 3, stride, c, top + above, top + below, top + y, 0, height);
                        image[target + c] = (byte)((h * verticalSpan + v * horizontalSpan) / (horizontalSpan + verticalSpan));
                    }
                }
            }
        }
    }

    // Undimmed artwork has thin dark Latin/Cyrillic type over identical paper.
    // A horizontal morphological closing removes residual narrow ink strokes.
    public static void CleanStoryIndex(byte[] image, byte[] alternate, int width, int height, int stride)
    {
        int[,] rows = {
            {1135,400,1410,443},{1115,495,1430,536},{1160,588,1390,629},
            {1135,679,1415,721},{1140,774,1415,816},{1055,864,1480,905},
            {1050,955,1485,998},{1070,1047,1480,1090}
        };
        for (int i=0;i<rows.GetLength(0);i++) {
            int left=rows[i,0],top=rows[i,1],right=rows[i,2],bottom=rows[i,3];
            int n=right-left;
            var merged=new byte[n]; var dilated=new byte[n];
            for(int y=top;y<bottom;y++) {
                for(int x=left;x<right;x++) {
                    int k=y*stride+x*3;
                    merged[x-left]=Math.Max(image[k+1],alternate[k+1]);
                }
                for(int x=0;x<n;x++) {
                    byte max=0;
                    for(int k=Math.Max(0,x-4);k<=Math.Min(n-1,x+4);k++) max=Math.Max(max,merged[k]);
                    dilated[x]=max;
                }
                for(int x=0;x<n;x++) {
                    byte min=255;
                    for(int k=Math.Max(0,x-4);k<=Math.Min(n-1,x+4);k++) min=Math.Min(min,dilated[k]);
                    int offset=y*stride+(x+left)*3;
                    int change=Math.Max(0,min-image[offset+1]);
                    // Maintain exact paper color and cap correction near decoration.
                    int feather=Math.Min(6,Math.Min(Math.Min(x,n-1-x),Math.Min(y-top,bottom-1-y)));
                    change=Math.Min(change,45)*feather/6;
                    for(int c=0;c<3;c++) image[offset+c]=(byte)Math.Min(255,image[offset+c]+change);
                }
            }
        }
    }
    private static bool[] TextMask(byte[] image, int stride, int left, int top, int width, int height, int radius, bool darkInk, bool neutralWhite, bool quizDark)
    {
        var ink = new bool[width * height];
        for (int y = 0; y < height; y++)
        {
            for (int x = 0; x < width; x++)
            {
                int k = (y + top) * stride + (x + left) * 3;
                ink[y * width + x] = neutralWhite ? image[k] > 135 && image[k+1] > 165 && image[k+2] > 185 && Math.Abs(image[k+2]-image[k+1]) < 45 && Math.Abs(image[k+1]-image[k]) < 45 : darkInk ? image[k + 2] < (quizDark ? 155 : 112) : image[k + 2] > 146 && image[k + 1] > 141;
            }
        }
        var mask = new bool[ink.Length];
        for (int y = 0; y < height; y++)
            for (int x = 0; x < width; x++)
                if (ink[y * width + x])
                    for (int dy = Math.Max(0, y - radius); dy <= Math.Min(height - 1, y + radius); dy++)
                        for (int dx = Math.Max(0, x - radius); dx <= Math.Min(width - 1, x + radius); dx++)
                            mask[dy * width + dx] = true;
        return mask;
    }

    private static bool[] FindInk(byte[] image, int width, int height, int stride, int start, int end, int rowOffset, int redStart, int redEnd, int radius)
    {
        var mask = new bool[width * height];
        for (int y = start; y < end; y++)
        {
            for (int x = 0; x < width; x++)
            {
                int k = (y + rowOffset) * stride + x * 3;
                int blue = image[k], green = image[k + 1], red = image[k + 2];
                bool white = blue >= 146 && Math.Abs(red - green) <= 13 && Math.Abs(red - blue) <= 13;
                bool redCaption = y >= redStart && y <= redEnd && x >= 630 && x <= 1390
                    && red >= 80 && red > 2.7 * green && green < blue + 20;
                mask[y * width + x] = white || redCaption;
            }
        }

        // The source glyphs include a soft black outline around the white fill.
        var horizontal = new bool[mask.Length];
        for (int y = start; y < end; y++)
        {
            int previous = -radius - 1;
            for (int x = 0; x < width; x++)
            {
                int k = y * width + x;
                if (mask[k]) previous = x;
                horizontal[k] = x - previous <= radius;
            }
            previous = width + radius;
            for (int x = width - 1; x >= 0; x--)
            {
                int k = y * width + x;
                if (mask[k]) previous = x;
                horizontal[k] |= previous - x <= radius;
            }
        }
        Array.Clear(mask, 0, mask.Length);
        for (int x = 0; x < width; x++)
        {
            int previous = -radius - 1;
            for (int y = start; y < end; y++)
            {
                int k = y * width + x;
                if (horizontal[k]) previous = y;
                mask[k] = y - previous <= radius;
            }
            previous = end + radius;
            for (int y = end - 1; y >= start; y--)
            {
                int k = y * width + x;
                if (horizontal[k]) previous = y;
                mask[k] |= previous - y <= radius;
            }
        }
        return mask;
    }

    public static void Restore(byte[] english, byte[][] alternates, int[] offsets, int width, int height, int stride, int start, int end, int redStart, int redEnd, int radius)
    {
        var englishInk = FindInk(english, width, height, stride, start, end, 0, redStart, redEnd, radius);
        var alternateInk = new bool[alternates.Length][];
        for (int i = 0; i < alternates.Length; i++)
        {
            int first = Math.Max(start, -offsets[i]);
            int last = Math.Min(end, alternates[i].Length / stride - offsets[i]);
            alternateInk[i] = FindInk(alternates[i], width, height, stride, first, last, offsets[i], redStart, redEnd, radius);
        }
        var gaps = new bool[width * height];
        for (int y = start; y < end; y++)
        {
            for (int x = 0; x < width; x++)
            {
                int pixel = y * width + x;
                if (!englishInk[pixel]) continue;
                int target = y * stride + x * 3;
                gaps[pixel] = true;
                int bestOffset = -1, bestScore = int.MaxValue, bestSource = -1;
                for (int i = 0; i < alternates.Length; i++)
                {
                    int offset = target + offsets[i] * stride;
                    if (offset < 0 || offset + 2 >= alternates[i].Length || alternateInk[i][pixel]) continue;
                    if (radius < 37 && i > 0)
                    {
                        int score = AlignmentError(english, alternates[i], englishInk, alternateInk[i], width, stride, x, y, start, end);
                        if (score < bestScore)
                        {
                            bestOffset = offset;
                            bestScore = score;
                            bestSource = i;
                        }
                        continue;
                    }
                    Array.Copy(alternates[i], offset, english, target, 3);
                    gaps[pixel] = false;
                    break;
                }
                if (gaps[pixel] && bestScore <= 42)
                {
                    Array.Copy(alternates[bestSource], bestOffset, english, target, 3);
                    gaps[pixel] = false;
                }
            }
        }

        // Where both versions have text, interpolate the adjacent clear pixels.
        for (int y = start; y < end; y++)
        {
            int x = 0;
            while (x < width)
            {
                if (!gaps[y * width + x]) { x++; continue; }
                int left = x - 1;
                while (x < width && gaps[y * width + x]) x++;
                int right = x;
                for (int missing = left + 1; missing < right; missing++)
                {
                    int above = y - 1, below = y + 1;
                    while (above >= start && gaps[above * width + missing]) above--;
                    while (below < end && gaps[below * width + missing]) below++;
                    int target = y * stride + missing * 3;
                    int horizontalSpan = right - left;
                    int verticalSpan = below - above;
                    for (int channel = 0; channel < 3; channel++)
                    {
                        int h = Interpolate(english, y * stride, 3, channel, left, right, missing, 0, width);
                        int v = Interpolate(english, missing * 3, stride, channel, above, below, y, 0, height);
                        english[target + channel] = (byte)((h * verticalSpan + v * horizontalSpan) / (horizontalSpan + verticalSpan));
                    }
                }
            }
        }
    }

    private static int AlignmentError(byte[] image, byte[] alternate, bool[] imageInk, bool[] alternateInk, int width, int stride, int x, int y, int start, int end)
    {
        int distance = 0, samples = 0;
        for (int axis = 0; axis < 2; axis++)
        {
            for (int shift = -120; shift <= 120; shift += 60)
            {
                if (shift == 0) continue;
                int sx = axis == 0 ? x + shift : x;
                int sy = axis == 1 ? y + shift : y;
                if (sx < 0 || sx >= width || sy < start || sy >= end) continue;
                int pixel = sy * width + sx;
                if (imageInk[pixel] || alternateInk[pixel]) continue;
                int k = sy * stride + sx * 3;
                for (int c = 0; c < 3; c++) distance += Math.Abs(image[k + c] - alternate[k + c]);
                samples++;
            }
        }
        return samples > 0 ? distance / (samples * 3) : 36;
    }

    public static byte[] AlignRows(byte[] source, int stride, int height, int scale, int offset)
    {
        var aligned = new byte[height * stride];
        int sourceHeight = source.Length / stride;
        for (int y = 0; y < height; y++)
        {
            int sourceRow = y * scale + offset;
            if (sourceRow < 0 || sourceRow >= sourceHeight)
            {
                // Unavailable rows are treated as ink and excluded from restoration.
                for (int x = 0; x < stride; x++) aligned[y * stride + x] = 255;
                continue;
            }
            int first = sourceRow * stride;
            int second = Math.Min(sourceRow + scale - 1, sourceHeight - 1) * stride;
            int target = y * stride;
            for (int x = 0; x < stride; x++)
                aligned[target + x] = (byte)((source[first + x] + source[second + x] + 1) / 2);
        }
        return aligned;
    }

    private static int Interpolate(byte[] image, int origin, int step, int channel, int first, int last, int target, int min, int max)
    {
        int left = image[origin + Math.Max(first, min) * step + channel];
        int right = image[origin + Math.Min(last, max - 1) * step + channel];
        if (first < min) return right;
        if (last >= max) return left;
        return (left * (last - target) + right * (target - first)) / (last - first);
    }
}
