require 'helper'
require 'sqlite3'
require 'tempfile'

class TestPhashion < Minitest::Test

  def test_text_hash
    matches = Tempfile.open('foo') do |f|
      100.times { |i|
        f.write "hello world #{i}"
      }
      f.close
      a = Phashion.texthash_for f.path
      b = Phashion.texthash_for f.path

      assert_operator a.length, :>, 0
      assert_operator b.length, :>, 0
      a.each { |hash| assert_instance_of Phashion::TextHashPoint, hash }
      b.each { |hash| assert_instance_of Phashion::TextHashPoint, hash }

      Phashion.textmatches_for(a, b)
    end
    assert_operator matches.length, :>, 0
    matches.each { |match| assert_instance_of Phashion::TextMatch, match }
  end

  def split(hash)
    r = hash & 0xFFFFFFFF
    l = (hash >> 32) & 0xFFFFFFFF
    [l, r]
  end

  def test_db_bad_arg
    db = SQLite3::Database.new ':memory:'
    return unless db.respond_to? :enable_load_extension

    db.enable_load_extension true
    db.load_extension Phashion.so_file

    res = db.execute "SELECT hamming_distance('foo', 'bar', 'baz', 'zot')"
    assert_equal [[0]], res
  end

  def test_db_extension
    db = SQLite3::Database.new ':memory:'
    return unless db.respond_to? :enable_load_extension

    db.enable_load_extension true
    db.load_extension Phashion.so_file

    db.execute <<-eosql
  CREATE TABLE "images" (
    "id" INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
    "fingerprint_l" integer NOT NULL,
    "fingerprint_r" integer NOT NULL)
    eosql

    jpg = File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg'
    png = File.dirname(__FILE__) + '/png/Broccoli_Super_Food.png'

    hash1 = Phashion.image_hash_for jpg
    hash2 = Phashion.image_hash_for png

    l, r = split hash1
    db.execute "INSERT INTO images (fingerprint_l, fingerprint_r) VALUES (#{l}, #{r})"

    expected = Phashion.hamming_distance hash1, hash2

    l, r = split hash2
    rows = db.execute "SELECT hamming_distance(fingerprint_l, fingerprint_r, #{l}, #{r}) FROM images"
    assert_equal expected, rows.first.first
  end

  def test_mh_hash_for
    jpg = File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg'
    png = File.dirname(__FILE__) + '/png/Broccoli_Super_Food.png'

    hash1 = Phashion.mh_hash_for jpg
    hash2 = Phashion.mh_hash_for png

    assert_kind_of Array, hash1
    assert_kind_of Array, hash2
    assert_in_delta 0.100, Phashion.hamming_distance2(hash1, hash2), 0.028
  end

  def test_mh_distance_from
    jpg = File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg'
    png = File.dirname(__FILE__) + '/png/Broccoli_Super_Food.png'

    assert_in_delta 0.100, Phashion::Image.new(jpg).mh_distance_from(Phashion::Image.new(png)), 0.028
  end

  def test_duplicate_detection
    files = %w(86x86-0a1e.jpeg 86x86-83d6.jpeg 86x86-a855.jpeg)
    images = files.map {|f| Phashion::Image.new("#{File.dirname(__FILE__) + '/../test/jpg/'}#{f}")}
    assert_duplicate images[0], images[1]
    assert_duplicate images[1], images[2]
    assert_duplicate images[0], images[2]
  end

  def test_duplicate_detection_2
    files = %w(b32aade8c590e2d776c24f35868f0c7a588f51e1.jpeg df9cc82f5b32d7463f36620c61854fde9d939f7f.jpeg e7397898a7e395c2524978a5e64de0efabf08290.jpeg)
    images = files.map {|f| Phashion::Image.new("#{File.dirname(__FILE__) + '/../test/jpg/'}#{f}")}
    assert_duplicate images[0], images[1]
    assert_duplicate images[1], images[2]
    assert_duplicate images[0], images[2]
  end

  def test_not_duplicate
    files = %w(86x86-0a1e.jpeg 86x86-83d6.jpeg 86x86-a855.jpeg avatar.jpg)
    images = files.map {|f| Phashion::Image.new("#{File.dirname(__FILE__) + '/../test/jpg/'}#{f}")}
    assert_not_duplicate images[0], images[3]
    assert_not_duplicate images[1], images[3]
    assert_not_duplicate images[2], images[3]
  end

  def test_multiple_types
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    png = Phashion::Image.new(File.dirname(__FILE__) + '/png/Broccoli_Super_Food.png')
    gif = Phashion::Image.new(File.dirname(__FILE__) + '/gif/Broccoli_Super_Food.gif')
    assert_duplicate jpg, png
    assert_duplicate gif, png
    assert_duplicate jpg, gif
  end

  def test_fingerprint_png_is_different
    png1 = Phashion::Image.new(File.dirname(__FILE__) + '/png/Broccoli_Super_Food.png')
    png2 = Phashion::Image.new(File.dirname(__FILE__) + '/png/linux.png')
    png3 = Phashion::Image.new(File.dirname(__FILE__) + '/png/grass.png')
    png4 = Phashion::Image.new(File.dirname(__FILE__) + '/png/Broccoli_Super_Food.png')

    fingerprints = []
    fingerprints << png1.fingerprint
    fingerprints << png2.fingerprint
    fingerprints << png3.fingerprint
    fingerprints << png4.fingerprint

    assert fingerprints.uniq.size == 3, "array should contain 3 unique fingerprints"
  end


  def test_duplicate_with_custom_distance_threshold
  # note: this test depends on the smaller_jpg test still asserting a distance of 2
  # note-2: threshold is a :less-than-or-equal-to comparison, which is a change from version 1.0.8
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.100px.jpg')

    refute(jpg.duplicate?(jpg_x, threshold: 1))
    assert(jpg.duplicate?(jpg_x, threshold: 2))
  end

   def test_duplicate_meta_methods
    # note: this test depends on the smaller_jpg test still asserting a distance of 2
    # note-2: threshold is a :less-than-or-equal-to comparison, which is a change from version 1.0.8
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.100px.jpg')

    refute(jpg.dupe_at_threshold_1?(jpg_x))
    assert(jpg.dupe_at_threshold_2?(jpg_x))
    assert_raises(NoMethodError) { jpg.dupe_at_threshold_100?(jpg_x) }
  end


  ### distance methods
  def test_distance_from_jpg_to_png_dupe
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    png = Phashion::Image.new(File.dirname(__FILE__) + '/png/Broccoli_Super_Food.png')

    assert_equal(jpg.distance_from(png), 0)
  end

  def test_distance_from_lossy_jpg
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.lossy.jpg')

    assert_equal(jpg.distance_from(jpg_x), 0)
  end

  def test_distance_from_smaller_jpg
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.100px.jpg')

    assert_equal(jpg.distance_from(jpg_x), 2)
  end

  def test_distance_from_color_correction
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.color-corrected.jpg')

    assert_equal(jpg.distance_from(jpg_x), 2)
  end

  def test_distance_from_black_and_white
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.bw.jpg')

    assert_equal(jpg.distance_from(jpg_x), 2)
  end

  def test_distance_from_bounding_box
    # Control-image is cropped to remove empty whitespace around image details
    # from 500x349 to 466x312
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.bounding-box.jpg')

    assert_equal(jpg.distance_from(jpg_x), 12)
  end

  def test_distance_from_rotation_of_5degrees_c2
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.rotate5cw.jpg')

    assert_equal(jpg.distance_from(jpg_x), 14)
  end


  def test_distance_from_horizontal_flip
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.horizontal-flip.jpg')

    assert_operator(jpg.distance_from(jpg_x), :>, Phashion::DEFAULT_DUPE_THRESHOLD)
  end

  def test_duplicate_with_module_method
    jpg = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    jpg_x = Phashion::Image.new(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.bw.jpg')

    assert_duplicate_with_module_method(jpg, jpg_x)
  end

  def test_fingerprint_raises_for_jpeg_without_image_data
    with_jpeg_without_image_data do |image|
      assert_raises(RuntimeError) { image.fingerprint }
    end
  end

  def test_fingerprint_raises_for_bmp_with_invalid_dimensions
    header = ['BM', 54, 0, 54, 40, 240, 0x7FFFFFFF, 1, 24, 0, 0, 0, 0, 0, 0].pack('a2VVVVVVvvVVVVVV')

    Tempfile.open(['oversized', '.bmp']) do |file|
      file.binmode
      file.write(header)
      file.flush

      assert_raises(RuntimeError) { Phashion::Image.new(file.path).fingerprint }
    end
  end

  def test_fingerprint_raises_for_jpeg_with_huge_dimensions
    jpeg = File.binread(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')
    sof = jpeg.index("\xFF\xC0".b) || jpeg.index("\xFF\xC2".b)
    jpeg[sof + 5, 4] = [65_500, 65_500].pack('nn')

    Tempfile.open(['huge', '.jpg']) do |file|
      file.binmode
      file.write(jpeg)
      file.flush

      assert_raises(RuntimeError) { Phashion::Image.new(file.path).fingerprint }
    end
  end

  def test_mh_fingerprint_raises_for_jpeg_without_image_data
    with_jpeg_without_image_data do |image|
      assert_raises(RuntimeError) { image.mh_fingerprint }
    end
  end

  def test_texthash_raises_for_missing_file
    assert_raises(RuntimeError) { Phashion.texthash_for('/missing/file.txt') }
  end

  def test_fingerprint_survives_finished_child_processes
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'image.tif')
      assert system('convert', File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg', path)
      expected = Phashion::Image.new(path).fingerprint
      running = true
      spawner = Thread.new { Process.wait(spawn('true')) while running }

      begin
        10.times { assert_equal expected, Phashion::Image.new(path).fingerprint }
      ensure
        running = false
        spawner.join
      end
    end
  end

  def test_fingerprint_does_not_leak_on_truncated_png
    skip unless File.exist?('/proc/self/status')

    path = File.dirname(__FILE__) + '/png/truncated.png'
    5.times { assert_raises(RuntimeError) { Phashion::Image.new(path).fingerprint } }
    before = resident_memory_kb
    100.times { assert_raises(RuntimeError) { Phashion::Image.new(path).fingerprint } }

    assert_operator resident_memory_kb - before, :<, 20_000
  end

  private

  def with_jpeg_without_image_data
    jpeg = File.binread(File.dirname(__FILE__) + '/jpg/Broccoli_Super_Food.jpg')

    Tempfile.open(['no_image_data', '.jpg']) do |file|
      file.binmode
      file.write(jpeg[0...jpeg.index("\xFF\xDA".b)] + "\xFF\xD9".b)
      file.flush

      yield Phashion::Image.new(file.path)
    end
  end

  def resident_memory_kb
    File.read('/proc/self/status')[/VmRSS:\s+(\d+)/, 1].to_i
  end

  def assert_duplicate(a, b)
    assert a.duplicate?(b), "#{a.filename} not dupe of #{b.filename}"
  end

  def assert_not_duplicate(a, b)
    assert !a.duplicate?(b), "#{a.filename} dupe of #{b.filename}"
  end

  def assert_duplicate_with_module_method(a, b)
    assert Phashion.duplicate?(a.fingerprint, b.fingerprint), "#{a.filename} not dupe of #{b.filename}"
  end
end
