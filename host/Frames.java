import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

/** Read raw instrumentation status on stdin. Only complete PNGs enter the report. */
public final class Frames {
    private static void require(boolean ok, String message) throws IOException {
        if (!ok) throw new IOException(message);
    }

    private static long verify(Path output, String reference, String name, String encoded) throws IOException {
        byte[] bytes = Base64.getDecoder().decode(encoded);
        require(bytes.length >= 32 && bytes[0] == (byte)137 && bytes[1] == 'P' && bytes[2] == 'N'
                && bytes[3] == 'G' && bytes[bytes.length-8] == 'I' && bytes[bytes.length-7] == 'E'
                && bytes[bytes.length-6] == 'N' && bytes[bytes.length-5] == 'D', "Invalid PNG: " + name);
        BufferedImage image = ImageIO.read(new ByteArrayInputStream(bytes));
        require(image != null, "Unreadable capture: " + name);
        int w = image.getWidth(), h = image.getHeight();
        BufferedImage baseline = null;
        if (!reference.isEmpty()) {
            baseline = ImageIO.read(Paths.get(reference, name).toFile());
            require(baseline != null, "Unreadable reference: " + name);
        }
        boolean resized = baseline != null && (baseline.getWidth() != w || baseline.getHeight() != h);
        long different = 0;
        int first = image.getRGB(0,0);
        boolean hasContent = false;
        for (int y = 0; y < h; ++y) {
            for (int x = 0; x < w; ++x) {
                int pixel = image.getRGB(x,y);
                if (pixel != first) hasContent = true;
                if (baseline != null && (resized || pixel != baseline.getRGB(x,y))) different++;
            }
        }
        Files.write(output.resolve(name),bytes,StandardOpenOption.CREATE_NEW);
        System.out.printf(Locale.ROOT,
            "{\"png\":\"%s\",\"width\":%d,\"height\":%d,\"differentPixels\":%s,\"resized\":%b,\"blank\":%b}%n",
            name,w,h,baseline == null ? "null" : Long.toString(different),resized,!hasContent);
        require(hasContent, "Blank window: " + name);
        return different;
    }

    private static void parse(String[] args) throws IOException {
        Path output = Paths.get(args[0]);
        int expected = Integer.parseInt(args[2]);
        int count = 0;
        boolean code = false, pass = false;
        String firstDifference = null;
        BufferedReader in = new BufferedReader(new InputStreamReader(System.in,StandardCharsets.UTF_8));
        StringBuilder data = new StringBuilder();
        String line;
        final String png = "INSTRUMENTATION_STATUS: tide_png=";
        final String frame = "INSTRUMENTATION_STATUS: tide_frame=";
        final String error = "INSTRUMENTATION_RESULT: tide_error=";
        while ((line = in.readLine()) != null) {
            if (line.startsWith(png)) {
                data.append(line.substring(png.length()));
                require(data.length() <= 64000000, "Frame exceeds 64 MB encoded");
            } else if (line.startsWith(frame)) {
                count++;
                require(count <= expected && line.equals(frame + count), "Unexpected capture order at " + count);
                String name = String.format(Locale.ROOT,"%03d.png",count);
                long delta = verify(output, args[1], name, data.toString());
                if (delta != 0 && firstDifference == null) firstDifference = name + ": " + delta + (delta == 1 ? " pixel differs" : " pixels differ");
                data.setLength(0);
            } else if (line.startsWith(error)) {
                throw new IOException(line.substring(error.length()));
            } else if (line.equals("INSTRUMENTATION_CODE: -1")) {
                code = true;
            } else if (line.equals("INSTRUMENTATION_RESULT: tide_pass=" + expected)) {
                pass = true;
            } else if (line.startsWith("INSTRUMENTATION_FAILED") || line.startsWith("INSTRUMENTATION_RESULT: shortMsg=")) {
                throw new IOException(line);
            }
        }
        require(code && pass && count == expected && data.length() == 0,
                "Incomplete test result: " + count + "/" + expected + " captures. Check the device and app.");
        if (firstDifference != null) throw new IOException(firstDifference);
    }

    public static void main(String[] args) {
        try { parse(args); }
        catch (Exception ex) { System.err.println(ex.getMessage()); System.exit(1); }
    }
}
