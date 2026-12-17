using System.Buffers.Binary;
using System.IO.Compression;
using System.Text;

namespace Kiberkit.Core.Qr;

/// <summary>
/// Small self-contained QR Code encoder (byte mode, ECC level M, versions 1..10)
/// plus PNG writer. No external packages are required.
/// </summary>
public static class QrCode
{
    // Raw codewords (data + ECC) for versions 1..10.
    private static readonly int[] RawCodewords = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346];
    // ECC codewords per block and number of blocks for ECC level M.
    private static readonly int[] EccPerBlockM = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26];
    private static readonly int[] NumBlocksM = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5];
    private static readonly int[][] AlignmentPositions =
    [
        [],
        [],
        [6, 18],
        [6, 22],
        [6, 26],
        [6, 30],
        [6, 34],
        [6, 22, 38],
        [6, 24, 42],
        [6, 26, 46],
        [6, 28, 50],
    ];

    public static bool[,] Encode(string text)
    {
        if (string.IsNullOrEmpty(text)) throw new ArgumentException("text is required", nameof(text));
        var data = Encoding.UTF8.GetBytes(text);
        var version = 0;
        for (var v = 1; v <= 10; v++)
        {
            var countBits = v <= 9 ? 8 : 16;
            var capacityBits = DataCodewordsM(v) * 8;
            if (4 + countBits + data.Length * 8 <= capacityBits)
            {
                version = v;
                break;
            }
        }
        if (version == 0) throw new ArgumentException("QR payload is too long (max ~213 bytes)", nameof(text));

        var codewords = BuildCodewords(data, version);
        var matrix = BuildMatrix(version, codewords);
        return matrix;
    }

    public static byte[] EncodePng(string text, int moduleSize = 4, int quietZone = 4)
    {
        if (moduleSize < 1) throw new ArgumentOutOfRangeException(nameof(moduleSize));
        if (quietZone < 0) throw new ArgumentOutOfRangeException(nameof(quietZone));
        var modules = Encode(text);
        var size = modules.GetLength(0);
        var pixels = (size + quietZone * 2) * moduleSize;
        var stride = pixels;
        var raw = new byte[pixels * (stride + 1)];
        var offset = 0;
        for (var y = 0; y < pixels; y++)
        {
            raw[offset++] = 0; // filter type None
            var my = y / moduleSize - quietZone;
            for (var x = 0; x < pixels; x++)
            {
                var mx = x / moduleSize - quietZone;
                var dark = mx >= 0 && my >= 0 && mx < size && my < size && modules[my, mx];
                raw[offset++] = dark ? (byte)0 : (byte)255;
            }
        }

        using var compressed = new MemoryStream();
        using (var zlib = new ZLibStream(compressed, CompressionLevel.Optimal, leaveOpen: true))
            zlib.Write(raw);
        var idat = compressed.ToArray();

        using var png = new MemoryStream();
        png.Write([137, 80, 78, 71, 13, 10, 26, 10]);
        Span<byte> ihdr = stackalloc byte[13];
        BinaryPrimitives.WriteInt32BigEndian(ihdr[..4], pixels);
        BinaryPrimitives.WriteInt32BigEndian(ihdr.Slice(4, 4), pixels);
        ihdr[8] = 8; // bit depth
        ihdr[9] = 0; // grayscale
        ihdr[10] = 0;
        ihdr[11] = 0;
        ihdr[12] = 0;
        WriteChunk(png, "IHDR", ihdr.ToArray());
        WriteChunk(png, "IDAT", idat);
        WriteChunk(png, "IEND", []);
        return png.ToArray();
    }

    private static void WriteChunk(Stream stream, string type, byte[] data)
    {
        Span<byte> len = stackalloc byte[4];
        BinaryPrimitives.WriteInt32BigEndian(len, data.Length);
        stream.Write(len);
        var typeBytes = Encoding.ASCII.GetBytes(type);
        stream.Write(typeBytes);
        stream.Write(data);
        var crc = Crc32.Compute(typeBytes, data);
        Span<byte> crcBytes = stackalloc byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(crcBytes, crc);
        stream.Write(crcBytes);
    }

    private static int DataCodewordsM(int version) =>
        RawCodewords[version] - EccPerBlockM[version] * NumBlocksM[version];

    private static byte[] BuildCodewords(byte[] data, int version)
    {
        var capacityBits = DataCodewordsM(version) * 8;
        var bits = new List<int>(capacityBits);
        void Append(int value, int length)
        {
            for (var i = length - 1; i >= 0; i--) bits.Add((value >> i) & 1);
        }

        Append(0b0100, 4); // byte mode
        Append(data.Length, version <= 9 ? 8 : 16);
        foreach (var b in data) Append(b, 8);
        var terminator = Math.Min(4, capacityBits - bits.Count);
        for (var i = 0; i < terminator; i++) bits.Add(0);
        while (bits.Count % 8 != 0) bits.Add(0);

        var dataCodewords = new List<byte>(DataCodewordsM(version));
        for (var i = 0; i < bits.Count; i += 8)
        {
            var value = 0;
            for (var j = 0; j < 8; j++) value = (value << 1) | bits[i + j];
            dataCodewords.Add((byte)value);
        }
        var pad = 0;
        while (dataCodewords.Count < DataCodewordsM(version))
            dataCodewords.Add(pad++ % 2 == 0 ? (byte)0xEC : (byte)0x11);

        // Split into blocks, add Reed-Solomon ECC and interleave.
        var rawCodewords = RawCodewords[version];
        var numBlocks = NumBlocksM[version];
        var eccLen = EccPerBlockM[version];
        var numShortBlocks = numBlocks - rawCodewords % numBlocks;
        var shortBlockLen = rawCodewords / numBlocks;
        var blocks = new List<byte[]>(numBlocks);
        var eccBlocks = new List<byte[]>(numBlocks);
        var divisor = ReedSolomonDivisor(eccLen);
        var dataIndex = 0;
        for (var i = 0; i < numBlocks; i++)
        {
            var dataLen = shortBlockLen - eccLen + (i < numShortBlocks ? 0 : 1);
            var block = new byte[dataLen];
            Array.Copy(dataCodewords.ToArray(), dataIndex, block, 0, dataLen);
            dataIndex += dataLen;
            blocks.Add(block);
            eccBlocks.Add(ReedSolomonRemainder(block, divisor));
        }

        var result = new List<byte>(rawCodewords);
        var maxDataLen = blocks.Max(b => b.Length);
        for (var i = 0; i < maxDataLen; i++)
            foreach (var block in blocks)
                if (i < block.Length) result.Add(block[i]);
        for (var i = 0; i < eccLen; i++)
            foreach (var ecc in eccBlocks) result.Add(ecc[i]);
        return result.ToArray();
    }

    private static byte GfMul(byte x, byte y)
    {
        var z = 0;
        for (var i = 7; i >= 0; i--)
        {
            z = (z << 1) ^ ((z >> 7) * 0x11D);
            z ^= ((y >> i) & 1) * x;
        }
        return (byte)z;
    }

    private static byte[] ReedSolomonDivisor(int degree)
    {
        var result = new byte[degree];
        result[degree - 1] = 1;
        byte root = 1;
        for (var i = 0; i < degree; i++)
        {
            for (var j = 0; j < degree; j++)
            {
                result[j] = GfMul(result[j], root);
                if (j + 1 < degree) result[j] ^= result[j + 1];
            }
            root = GfMul(root, 0x02);
        }
        return result;
    }

    private static byte[] ReedSolomonRemainder(byte[] data, byte[] divisor)
    {
        var result = new byte[divisor.Length];
        foreach (var b in data)
        {
            var factor = (byte)(b ^ result[0]);
            Array.Copy(result, 1, result, 0, result.Length - 1);
            result[^1] = 0;
            for (var i = 0; i < divisor.Length; i++)
                result[i] ^= GfMul(divisor[i], factor);
        }
        return result;
    }

    private sealed class Matrix
    {
        public readonly int Size;
        public readonly bool[,] Modules;
        public readonly bool[,] Function;

        public Matrix(int size)
        {
            Size = size;
            Modules = new bool[size, size];
            Function = new bool[size, size];
        }

        public void SetFunction(int x, int y, bool dark)
        {
            if (x < 0 || y < 0 || x >= Size || y >= Size) return;
            Modules[y, x] = dark;
            Function[y, x] = true;
        }
    }

    private static bool[,] BuildMatrix(int version, byte[] codewords)
    {
        var size = 17 + 4 * version;
        var m = new Matrix(size);

        // Timing patterns.
        for (var i = 0; i < size; i++)
        {
            m.SetFunction(6, i, i % 2 == 0);
            m.SetFunction(i, 6, i % 2 == 0);
        }
        // Finder patterns with separators.
        foreach (var (cx, cy) in new[] { (3, 3), (size - 4, 3), (3, size - 4) })
        {
            for (var dy = -4; dy <= 4; dy++)
            for (var dx = -4; dx <= 4; dx++)
            {
                var dist = Math.Max(Math.Abs(dx), Math.Abs(dy));
                m.SetFunction(cx + dx, cy + dy, dist != 2 && dist != 4);
            }
        }
        // Alignment patterns.
        var positions = AlignmentPositions[version];
        for (var i = 0; i < positions.Length; i++)
        for (var j = 0; j < positions.Length; j++)
        {
            if (i == 0 && j == 0 || i == 0 && j == positions.Length - 1 || i == positions.Length - 1 && j == 0) continue;
            var cx = positions[i];
            var cy = positions[j];
            for (var dy = -2; dy <= 2; dy++)
            for (var dx = -2; dx <= 2; dx++)
                m.SetFunction(cx + dx, cy + dy, Math.Max(Math.Abs(dx), Math.Abs(dy)) != 1);
        }
        DrawFormatBits(m, 0);
        DrawVersion(m, version);

        // Zigzag data placement.
        var bitIndex = 0;
        var totalBits = codewords.Length * 8;
        for (var right = size - 1; right >= 1; right -= 2)
        {
            if (right == 6) right = 5;
            var upward = ((right + 1) & 2) == 0;
            for (var vert = 0; vert < size; vert++)
            for (var j = 0; j < 2; j++)
            {
                var x = right - j;
                var y = upward ? size - 1 - vert : vert;
                if (m.Function[y, x]) continue;
                var dark = false;
                if (bitIndex < totalBits)
                {
                    var b = codewords[bitIndex >> 3];
                    dark = ((b >> (7 - (bitIndex & 7))) & 1) != 0;
                }
                m.Modules[y, x] = dark;
                bitIndex++;
            }
        }

        // Choose the mask with the lowest penalty.
        bool[,]? best = null;
        var bestPenalty = int.MaxValue;
        for (var mask = 0; mask < 8; mask++)
        {
            var candidate = new bool[size, size];
            Array.Copy(m.Modules, candidate, m.Modules.Length);
            for (var y = 0; y < size; y++)
            for (var x = 0; x < size; x++)
                if (!m.Function[y, x] && MaskBit(mask, x, y)) candidate[y, x] = !candidate[y, x];
            DrawFormatBits(candidate, m, mask);
            var penalty = Penalty(candidate);
            if (penalty < bestPenalty)
            {
                bestPenalty = penalty;
                best = candidate;
            }
        }
        return best!;
    }

    private static void DrawFormatBits(Matrix m, int mask)
    {
        var data = 0b00 << 3 | mask; // ECC level M format bits = 00
        var rem = data;
        for (var i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537);
        var bits = ((data << 10) | rem) ^ 0x5412;
        for (var i = 0; i <= 5; i++) m.SetFunction(8, i, ((bits >> i) & 1) != 0);
        m.SetFunction(8, 7, ((bits >> 6) & 1) != 0);
        m.SetFunction(8, 8, ((bits >> 7) & 1) != 0);
        m.SetFunction(7, 8, ((bits >> 8) & 1) != 0);
        for (var i = 9; i < 15; i++) m.SetFunction(14 - i, 8, ((bits >> i) & 1) != 0);
        var size = m.Size;
        for (var i = 0; i < 8; i++) m.SetFunction(size - 1 - i, 8, ((bits >> i) & 1) != 0);
        for (var i = 8; i < 15; i++) m.SetFunction(8, size - 15 + i, ((bits >> i) & 1) != 0);
        m.SetFunction(8, size - 8, true);
    }

    private static void DrawFormatBits(bool[,] modules, Matrix m, int mask)
    {
        var data = 0b00 << 3 | mask;
        var rem = data;
        for (var i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537);
        var bits = ((data << 10) | rem) ^ 0x5412;
        var size = modules.GetLength(0);
        void Set(int x, int y, int bit) => modules[y, x] = ((bits >> bit) & 1) != 0;
        for (var i = 0; i <= 5; i++) Set(8, i, i);
        Set(8, 7, 6);
        Set(8, 8, 7);
        Set(7, 8, 8);
        for (var i = 9; i < 15; i++) Set(14 - i, 8, i);
        for (var i = 0; i < 8; i++) Set(size - 1 - i, 8, i);
        for (var i = 8; i < 15; i++) Set(8, size - 15 + i, i);
        modules[size - 8, 8] = true;
    }

    private static void DrawVersion(Matrix m, int version)
    {
        if (version < 7) return;
        var rem = version;
        for (var i = 0; i < 12; i++) rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
        var bits = (version << 12) | rem;
        for (var i = 0; i < 18; i++)
        {
            var bit = ((bits >> i) & 1) != 0;
            var a = m.Size - 11 + i % 3;
            var b = i / 3;
            m.SetFunction(a, b, bit);
            m.SetFunction(b, a, bit);
        }
    }

    private static bool MaskBit(int mask, int x, int y) => mask switch
    {
        0 => (x + y) % 2 == 0,
        1 => y % 2 == 0,
        2 => x % 3 == 0,
        3 => (x + y) % 3 == 0,
        4 => (x / 3 + y / 2) % 2 == 0,
        5 => x * y % 2 + x * y % 3 == 0,
        6 => (x * y % 2 + x * y % 3) % 2 == 0,
        _ => ((x + y) % 2 + x * y % 3) % 2 == 0,
    };

    private static int Penalty(bool[,] modules)
    {
        var size = modules.GetLength(0);
        var result = 0;
        // Rule 1: runs of 5+ same-colored modules.
        for (var y = 0; y < size; y++)
        {
            var run = 1;
            for (var x = 1; x < size; x++)
            {
                if (modules[y, x] == modules[y, x - 1]) run++;
                else { if (run >= 5) result += 3 + (run - 5); run = 1; }
            }
            if (run >= 5) result += 3 + (run - 5);
        }
        for (var x = 0; x < size; x++)
        {
            var run = 1;
            for (var y = 1; y < size; y++)
            {
                if (modules[y, x] == modules[y - 1, x]) run++;
                else { if (run >= 5) result += 3 + (run - 5); run = 1; }
            }
            if (run >= 5) result += 3 + (run - 5);
        }
        // Rule 2: 2x2 blocks.
        for (var y = 0; y < size - 1; y++)
        for (var x = 0; x < size - 1; x++)
            if (modules[y, x] == modules[y, x + 1] && modules[y, x] == modules[y + 1, x] && modules[y, x] == modules[y + 1, x + 1])
                result += 3;
        // Rule 3: finder-like pattern 1:1:3:1:1 with 4 light modules.
        for (var y = 0; y < size; y++)
        for (var x = 0; x <= size - 11; x++)
        {
            if (MatchesFinderPattern(modules, x, y, true, false) || MatchesFinderPattern(modules, x, y, true, true))
                result += 40;
        }
        for (var x = 0; x < size; x++)
        for (var y = 0; y <= size - 11; y++)
        {
            if (MatchesFinderPattern(modules, x, y, false, false) || MatchesFinderPattern(modules, x, y, false, true))
                result += 40;
        }
        // Rule 4: dark/light balance.
        var dark = 0;
        for (var y = 0; y < size; y++)
        for (var x = 0; x < size; x++)
            if (modules[y, x]) dark++;
        var percent = dark * 100.0 / (size * size);
        result += (int)(Math.Abs(percent - 50) / 5) * 10;
        return result;
    }

    private static bool MatchesFinderPattern(bool[,] m, int x, int y, bool horizontal, bool reversed)
    {
        // 1:1:3:1:1 pattern with 4 light modules on one side.
        ReadOnlySpan<int> pattern = [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0];
        for (var i = 0; i < 11; i++)
        {
            var p = pattern[reversed ? 10 - i : i];
            var dark = horizontal ? m[y, x + i] : m[y + i, x];
            if ((p == 1) != dark) return false;
        }
        return true;
    }
}

internal static class Crc32
{
    private static readonly uint[] Table = BuildTable();

    private static uint[] BuildTable()
    {
        var table = new uint[256];
        for (uint i = 0; i < 256; i++)
        {
            var c = i;
            for (var k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[i] = c;
        }
        return table;
    }

    public static uint Compute(byte[] a, byte[] b)
    {
        var crc = 0xFFFFFFFFu;
        foreach (var value in a) crc = Table[(crc ^ value) & 0xFF] ^ (crc >> 8);
        foreach (var value in b) crc = Table[(crc ^ value) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFFu;
    }
}
